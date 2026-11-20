package com.gorilla.leading;

import java.time.Instant;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

final class TripSequencePredictor {
    private static final long MAX_STOP = 16 * 60 * 60 * 1000L;
    private static final double PLACE_RADIUS = 180;
    private static final double DEPARTURE_RADIUS = 200;

    record Leg(long start, long end, ParkingMemory.Point from, ParkingMemory.Point to, String destination) {}
    record Choice(ParkingMemory.Point point, String name, int count, double confidence) {}
    record Result(Choice next, Choice after, int samples) {}

    private record Transition(Leg previous, Leg next) {}

    static Result predict(List<Leg> legs, ParkingMemory.Point origin, long now, ZoneId zone) {
        ZonedDateTime departure = Instant.ofEpochMilli(now).atZone(zone);
        List<Leg> ordered = legs.stream().sorted(Comparator.comparingLong(Leg::start)).toList();
        List<Transition> transitions = new ArrayList<>();
        List<Leg> departures = new ArrayList<>();
        Leg previous = null;
        for (Leg leg : ordered) {
            if (leg.end > now) continue;
            if (linked(previous, leg)) transitions.add(new Transition(previous, leg));
            if (near(leg.from, origin, DEPARTURE_RADIUS)) departures.add(leg);
            previous = leg;
        }
        List<Leg> contextual = new ArrayList<>();
        if (previous != null && now - previous.end <= MAX_STOP && near(previous.to, origin, DEPARTURE_RADIUS)) {
            for (Transition match : transitions) {
                if (near(match.previous.from, previous.from, DEPARTURE_RADIUS)
                        && near(match.next.from, origin, DEPARTURE_RADIUS)
                        && sameTime(match.next.start, departure, zone)) contextual.add(match.next);
            }
        }
        Choice next = vote(contextual, departure, zone, 2, .6);
        int samples = contextual.size();
        if (next == null) {
            next = vote(departures, departure, zone, 2, .55);
            samples = departures.size();
        }
        if (next == null) return null;

        List<Leg> onward = new ArrayList<>();
        for (Transition match : transitions) {
            if (near(match.previous.from, origin, DEPARTURE_RADIUS) && near(match.previous.to, next.point, PLACE_RADIUS)
                    && sameTime(match.previous.start, departure, zone)) onward.add(match.next);
        }
        Choice after = vote(onward, departure, zone, 3, .7);
        return new Result(next, after, samples);
    }

    private static boolean linked(Leg previous, Leg next) {
        return previous != null && next.start >= previous.end && next.start - previous.end <= MAX_STOP
            && near(previous.to, next.from, PLACE_RADIUS);
    }

    private static Choice vote(List<Leg> legs, ZonedDateTime departure, ZoneId zone, int minimum, double threshold) {
        if (legs.size() < minimum) return null;
        ArrayList<Vote> groups = new ArrayList<>();
        double total = 0;
        for (Leg leg : legs) {
            if (near(leg.from, leg.to, DEPARTURE_RADIUS)) continue;
            ZonedDateTime when = Instant.ofEpochMilli(leg.start).atZone(zone);
            double weight = (bucket(when.getHour()) == bucket(departure.getHour()) ? 2 : 1)
                * (when.getDayOfWeek() == departure.getDayOfWeek() ? 1.5 : 1);
            Vote vote = groups.stream().filter(candidate -> near(candidate.point, leg.to, PLACE_RADIUS)).findFirst().orElse(null);
            if (vote == null) {
                vote = new Vote(leg.to, leg.destination);
                groups.add(vote);
            }
            vote.count++;
            vote.score += weight;
            total += weight;
        }
        Vote best = groups.stream().max(Comparator.comparingDouble(candidate -> candidate.score)).orElse(null);
        if (best == null || best.count < minimum || best.score / total < threshold) return null;
        return new Choice(best.point, best.name, best.count, best.score / total);
    }

    private static final class Vote {
        final ParkingMemory.Point point;
        final String name;
        int count;
        double score;
        Vote(ParkingMemory.Point point, String name) { this.point = point; this.name = name; }
    }

    private static boolean near(ParkingMemory.Point a, ParkingMemory.Point b, double threshold) {
        return JourneyStore.meters(a, b) <= threshold;
    }

    private static boolean sameTime(long start, ZonedDateTime departure, ZoneId zone) {
        ZonedDateTime when = Instant.ofEpochMilli(start).atZone(zone);
        return bucket(when.getHour()) == bucket(departure.getHour())
            && (when.getDayOfWeek().getValue() >= 6) == (departure.getDayOfWeek().getValue() >= 6);
    }

    private static int bucket(int hour) {
        if (hour >= 6 && hour < 11) return 0;
        if (hour >= 11 && hour < 14) return 1;
        if (hour >= 14 && hour < 18) return 2;
        if (hour >= 18 && hour < 22) return 3;
        return 4;
    }
}
