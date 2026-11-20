package com.gorilla.leading;

import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.location.Location;
import android.os.Handler;
import android.os.Looper;


import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;

final class JourneyStore extends SQLiteOpenHelper {
    static final int MAX_FIXES = 24_000;
    private static final int MAX_TRIPS = 300, MAX_VISITS = 800, MAX_PLACES = 200;
    private static final long MINUTE = 60_000;
    private static JourneyStore instance;

    record Fix(long time, ParkingMemory.Point point, double speed, double accuracy, double altitude) {
        boolean connects(Fix next) {
            long gap = next.time - time;
            return gap > 0 && gap <= 12_000 && meters(point, next.point) <= Math.max(80, gap / 10.0 + accuracy + next.accuracy);
        }

        boolean valid() {
            return time > 0 && point.valid() && accuracy >= 0 && accuracy <= 50
                && (Double.isNaN(speed) || (speed >= 0 && speed <= 350))
                && (Double.isNaN(altitude) || (altitude >= -500 && altitude <= 10000));
        }
    }

    record Trip(String id, List<Fix> fixes, String origin, String destination) {
        Fix first() { return fixes.get(0); }
        Fix last() { return fixes.get(fixes.size() - 1); }
        long duration() { return last().time - first().time; }

        double distance() {
            double sum = 0;
            for (int i = 1; i < fixes.size(); i++) {
                Fix a = fixes.get(i - 1), b = fixes.get(i);
                if (a.connects(b) && !(a.speed < 2 && b.speed < 2)) sum += meters(a.point, b.point);
            }
            return sum;
        }

        double topSpeed() {
            return fixes.stream().mapToDouble(Fix::speed).filter(Double::isFinite).max().orElse(Double.NaN);
        }

        Fix at(long time) {
            int lo = 0, hi = fixes.size() - 1;
            while (lo < hi) {
                int mid = (lo + hi + 1) >>> 1;
                if (fixes.get(mid).time <= time) lo = mid;
                else hi = mid - 1;
            }
            Fix a = fixes.get(lo);
            if (lo + 1 >= fixes.size()) return a;
            Fix b = fixes.get(lo + 1);
            if (!a.connects(b)) return a;
            double f = (time - a.time) / (double) (b.time - a.time);
            double lon = b.point.longitude() - a.point.longitude();
            lon -= Math.rint(lon / 360) * 360;
            double interpolated = a.point.longitude() + lon * f;
            interpolated = ((interpolated + 540) % 360) - 180;
            return new Fix(time, new ParkingMemory.Point(a.point.latitude() + (b.point.latitude() - a.point.latitude()) * f,
                interpolated), interpolate(a.speed, b.speed, f), a.accuracy, interpolate(a.altitude, b.altitude, f));
        }

        private static double interpolate(double a, double b, double f) {
            return Double.isFinite(a) && Double.isFinite(b) ? a + (b - a) * f : a;
        }
    }

    record Visit(String id, long arrival, long departure, ParkingMemory.Point point, String name, boolean driving) {}
    record Place(String id, ParkingMemory.Point point, String name) {}
    record Prediction(Place place, int count, double confidence, Place after, double afterConfidence) {}
    record Archive(List<Trip> trips, List<Visit> visits, List<Place> places) {}

    interface Query<T> { T run() throws Exception; }

    private final SharedPreferences preferences;
    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private long lastElapsed, lastPrune;
    private Fix prior, firstMoving, anchor, lastMoving;
    private String activeTrip, activeVisit;
    private boolean arrivedByCar;
    private int fixCount;

    private JourneyStore(Context context) { this(context, "journeys.db", "driving-options"); }

    JourneyStore(Context context, String file, String optionFile) {
        super(context, file, null, 1);
        preferences = context.getSharedPreferences(optionFile, Context.MODE_PRIVATE);
        setWriteAheadLoggingEnabled(true);
    }

    static synchronized JourneyStore get(Context context) {
        if (instance == null) instance = new JourneyStore(context.getApplicationContext());
        return instance;
    }

    SharedPreferences options() { return preferences; }

    @Override public void onConfigure(SQLiteDatabase db) {
        db.setForeignKeyConstraintsEnabled(true);
    }

    @Override public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE trips(id TEXT PRIMARY KEY,start INTEGER NOT NULL,end INTEGER NOT NULL," +
            "origin TEXT NOT NULL DEFAULT '',destination TEXT NOT NULL DEFAULT '')");
        db.execSQL("CREATE TABLE fixes(trip TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE," +
            "time INTEGER NOT NULL,lat REAL NOT NULL,lon REAL NOT NULL,speed REAL,accuracy REAL NOT NULL," +
            "altitude REAL,PRIMARY KEY(trip,time)) WITHOUT ROWID");
        db.execSQL("CREATE TABLE visits(id TEXT PRIMARY KEY,arrival INTEGER NOT NULL,departure INTEGER NOT NULL," +
            "lat REAL NOT NULL,lon REAL NOT NULL,name TEXT NOT NULL,driving INTEGER NOT NULL)");
        db.execSQL("CREATE TABLE places(id TEXT PRIMARY KEY,lat REAL NOT NULL,lon REAL NOT NULL,name TEXT NOT NULL)");
        db.execSQL("CREATE INDEX trips_by_start ON trips(start)");
        db.execSQL("CREATE INDEX visits_by_arrival ON visits(arrival)");
    }

    @Override public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        throw new IllegalStateException("Unknown journey database version");
    }

    <T> void async(Query<T> query, Consumer<T> result, Runnable failed) {
        writer.execute(() -> {
            try {
                T value = query.run();
                main.post(() -> result.accept(value));
            } catch (Exception e) {
                android.util.Log.w("GorillaJourney", "Journey operation failed", e);
                if (failed != null) main.post(failed);
            }
        });
    }

    void capture(Location location, String label) {
        if (location == null || !DrivingLocation.fresh(location, 10_000) || !location.hasAccuracy()) return;
        double speed = location.hasSpeed() && (!location.hasSpeedAccuracy() || location.getSpeedAccuracyMetersPerSecond() <= 5)
            ? location.getSpeed() * 3.6 : Double.NaN;
        double altitude = location.hasAltitude() && location.hasVerticalAccuracy() && location.getVerticalAccuracyMeters() <= 20
            ? location.getAltitude() : Double.NaN;
        Fix fix = new Fix(location.getTime(), new ParkingMemory.Point(location.getLatitude(), location.getLongitude()),
            speed, location.getAccuracy(), altitude);
        if (!fix.valid() || Math.abs(System.currentTimeMillis() - fix.time) > 10_000) return;
        long elapsed = location.getElapsedRealtimeMillis();
        async(() -> {
            if (elapsed <= lastElapsed || (prior != null && fix.time <= prior.time)) return null;
            lastElapsed = elapsed;
            record(fix, label == null ? "" : label);
            return null;
        }, ignored -> {}, null);
    }

    private void record(Fix fix, String label) {
        SQLiteDatabase db = getWritableDatabase();
        if (fix.time - lastPrune > 24 * 60 * MINUTE) {
            long retention = Math.max(1, preferences.getInt("tripDays", 30)) * 24 * 60 * MINUTE;
            db.delete("trips", "end < ? AND id != ?", new String[]{Long.toString(fix.time - retention), activeTrip == null ? "" : activeTrip});
            db.execSQL("DELETE FROM trips WHERE id IN (SELECT id FROM trips ORDER BY start DESC LIMIT -1 OFFSET " + MAX_TRIPS + ")");
            db.execSQL("DELETE FROM visits WHERE id IN (SELECT id FROM visits ORDER BY arrival DESC LIMIT -1 OFFSET " + MAX_VISITS + ")");
            lastPrune = fix.time;
        }

        if (prior != null && fix.time - prior.time > 180_000) {
            finishTrip();
            closeVisit(prior.time);
            anchor = null;
            firstMoving = null;
        }
        double measured = fix.speed;
        if (!Double.isFinite(measured) && prior != null && fix.time - prior.time >= 1000 && prior.connects(fix)) {
            double move = meters(prior.point, fix.point);
            if (move > Math.max(15, Math.max(prior.accuracy, fix.accuracy))) measured = 3600 * move / (fix.time - prior.time);
        }
        boolean driving = measured >= 12 && measured <= 350;
        boolean standing = !Double.isFinite(measured) || measured < 5;
        if (driving) {
            lastMoving = fix;
            arrivedByCar = true;
        }

        if (!preferences.getBoolean("recordTrips", true)) {
            finishTrip();
            firstMoving = null;
        } else if (activeTrip == null) {
            if (driving && firstMoving != null && firstMoving.connects(fix)) {
                startTrip(firstMoving, label);
                append(fix);
                firstMoving = null;
            } else firstMoving = driving ? fix : null;
        } else if (fixCount >= MAX_FIXES || (lastMoving != null && fix.time - lastMoving.time > 120_000)) {
            finishTrip();
            firstMoving = driving ? fix : null;
        } else if (fix.time - prior.time >= 500) {
            append(fix);
        }

        if (preferences.getBoolean("recordVisits", true)) {
            double radius = Math.max(25, preferences.getInt("visitRadius", 100));
            if (driving || (anchor != null && meters(anchor.point, fix.point) > radius)) {
                closeVisit(prior == null ? fix.time : prior.time);
                anchor = null;
            }
            if (standing && anchor == null) anchor = fix;
            long dwell = Math.max(1, preferences.getInt("visitMinutes", 10)) * MINUTE;
            if (anchor != null && activeVisit == null && standing && fix.time - anchor.time >= dwell) {
                activeVisit = UUID.randomUUID().toString();
                insertVisit(db, new Visit(activeVisit, anchor.time, 0, anchor.point, label, arrivedByCar));
                arrivedByCar = false;
            }
        } else {
            closeVisit(prior == null ? fix.time : prior.time);
            anchor = null;
        }
        prior = fix;
    }

    private void startTrip(Fix fix, String label) {
        activeTrip = UUID.randomUUID().toString();
        fixCount = 0;
        SQLiteDatabase db = getWritableDatabase();
        ContentValues row = new ContentValues();
        row.put("id", activeTrip);
        row.put("start", fix.time);
        row.put("end", fix.time);
        row.put("origin", label);
        db.insertOrThrow("trips", null, row);
        append(fix);
    }

    private void append(Fix fix) {
        SQLiteDatabase db = getWritableDatabase();
        db.beginTransaction();
        try {
            insertFix(db, activeTrip, fix);
            ContentValues update = new ContentValues();
            update.put("end", fix.time);
            db.update("trips", update, "id=?", new String[]{activeTrip});
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
        fixCount++;
    }

    private void finishTrip() {
        if (activeTrip != null && fixCount < 3) getWritableDatabase().delete("trips", "id=?", new String[]{activeTrip});
        activeTrip = null;
        fixCount = 0;
    }

    private void closeVisit(long time) {
        if (activeVisit == null) return;
        ContentValues row = new ContentValues();
        row.put("departure", time);
        getWritableDatabase().update("visits", row, "id=?", new String[]{activeVisit});
        activeVisit = null;
    }

    void finish() {
        async(() -> {
            finishTrip();
            if (prior != null) closeVisit(prior.time);
            anchor = null;
            firstMoving = null;
            return null;
        }, ignored -> {}, null);
    }

    List<Trip> trips(long from, long to) {
        ArrayList<Trip> trips = new ArrayList<>();
        SQLiteDatabase db = getReadableDatabase();
        try (Cursor rows = db.rawQuery("SELECT id,origin,destination FROM trips WHERE start>=? AND start<? ORDER BY start DESC",
                new String[]{Long.toString(from), Long.toString(to)})) {
            while (rows.moveToNext()) {
                String id = rows.getString(0);
                ArrayList<Fix> fixes = new ArrayList<>();
                try (Cursor data = db.rawQuery("SELECT time,lat,lon,speed,accuracy,altitude FROM fixes WHERE trip=? ORDER BY time",
                        new String[]{id})) {
                    while (data.moveToNext()) {
                        fixes.add(new Fix(data.getLong(0), point(data, 1), optional(data, 3), data.getDouble(4), optional(data, 5)));
                    }
                }
                if (fixes.size() >= 3) trips.add(new Trip(id, List.copyOf(fixes), rows.getString(1), rows.getString(2)));
            }
        }
        return List.copyOf(trips);
    }

    List<Visit> visits() {
        ArrayList<Visit> visits = new ArrayList<>();
        try (Cursor rows = getReadableDatabase().rawQuery(
                "SELECT id,arrival,departure,lat,lon,name,driving FROM visits ORDER BY arrival DESC LIMIT " + MAX_VISITS, null)) {
            while (rows.moveToNext()) visits.add(new Visit(rows.getString(0), rows.getLong(1), rows.getLong(2),
                point(rows, 3), rows.getString(5), rows.getInt(6) != 0));
        }
        return List.copyOf(visits);
    }

    List<Place> places() {
        ArrayList<Place> places = new ArrayList<>();
        try (Cursor rows = getReadableDatabase().rawQuery("SELECT id,lat,lon,name FROM places ORDER BY name COLLATE NOCASE", null)) {
            while (rows.moveToNext()) places.add(new Place(rows.getString(0), point(rows, 1), rows.getString(3)));
        }
        return List.copyOf(places);
    }

    Place savePlace(ParkingMemory.Point point, String name) {
        for (Place place : places()) {
            if (meters(place.point, point) <= 20) {
                Place updated = new Place(place.id, point, name);
                insertPlace(getWritableDatabase(), updated);
                return updated;
            }
        }
        Place created = new Place(UUID.randomUUID().toString(), point, name);
        insertPlace(getWritableDatabase(), created);
        return created;
    }

    void deletePlace(String id) { getWritableDatabase().delete("places", "id=?", new String[]{id}); }

    void deleteTrip(String id) {
        if (id.equals(activeTrip)) finishTrip();
        getWritableDatabase().delete("trips", "id=?", new String[]{id});
    }

    Prediction predict(ParkingMemory.Point origin, long now) {
        ArrayList<TripSequencePredictor.Leg> legs = new ArrayList<>();
        String sql = "SELECT t.start,t.end,t.destination,a.lat,a.lon,b.lat,b.lon FROM trips t "
            + "JOIN fixes a ON a.trip=t.id AND a.time=t.start JOIN fixes b ON b.trip=t.id AND b.time=t.end "
            + "WHERE t.id!=? AND t.end-t.start>=12000 ORDER BY t.start DESC LIMIT 300";
        try (Cursor rows = getReadableDatabase().rawQuery(sql, new String[]{activeTrip == null ? "" : activeTrip})) {
            while (rows.moveToNext()) {
                legs.add(new TripSequencePredictor.Leg(rows.getLong(0), rows.getLong(1), point(rows, 3), point(rows, 5), rows.getString(2)));
            }
        }
        ZoneId zone = ZoneId.systemDefault();
        TripSequencePredictor.Result result = TripSequencePredictor.predict(legs, origin, now, zone);
        if (result == null || result.after() == null) {
            addVisitLegs(legs);
            TripSequencePredictor.Result combined = TripSequencePredictor.predict(legs, origin, now, zone);
            if (result == null || (combined != null && combined.after() != null
                    && meters(result.next().point(), combined.next().point()) <= 180)) result = combined;
        }
        if (result == null) return null;
        List<Place> saved = places();
        return new Prediction(place(result.next(), saved), result.samples(), result.next().confidence(),
            result.after() == null ? null : place(result.after(), saved),
            result.after() == null ? 0 : result.after().confidence());
    }

    private void addVisitLegs(List<TripSequencePredictor.Leg> legs) {
        var ordered = visits().stream().sorted(java.util.Comparator.comparingLong(Visit::arrival)).toList();
        for (int i = 1; i < ordered.size(); i++) {
            Visit from = ordered.get(i - 1), to = ordered.get(i);
            long duration = to.arrival() - from.departure();
            if (!to.driving() || from.departure() < from.arrival() || duration < 15_000 || duration > 4 * 60 * MINUTE
                    || meters(from.point(), to.point()) < 200) continue;
            boolean recorded = legs.stream().anyMatch(leg -> leg.start() < to.arrival() && leg.end() > from.departure());
            if (!recorded) legs.add(new TripSequencePredictor.Leg(from.departure(), to.arrival(), from.point(), to.point(), to.name()));
        }
    }

    private Place place(TripSequencePredictor.Choice choice, List<Place> saved) {
        Place candidate = saved.stream().filter(value -> meters(value.point, choice.point()) <= 180).findFirst().orElse(null);
        return candidate != null ? candidate : new Place("", choice.point(), choice.name());
    }

    Archive archive() { return new Archive(trips(0, Long.MAX_VALUE), visits(), places()); }

    void replace(Archive archive) {
        SQLiteDatabase db = getWritableDatabase();
        db.beginTransaction();
        try {
            db.delete("trips", null, null);
            db.delete("visits", null, null);
            db.delete("places", null, null);
            for (Trip trip : archive.trips) {
                ContentValues row = new ContentValues();
                row.put("id", trip.id);
                row.put("start", trip.first().time);
                row.put("end", trip.last().time);
                row.put("origin", trip.origin);
                row.put("destination", trip.destination);
                db.insertOrThrow("trips", null, row);
                for (Fix fix : trip.fixes) insertFix(db, trip.id, fix);
            }
            for (Visit visit : archive.visits) insertVisit(db, visit);
            for (Place place : archive.places) insertPlace(db, place);
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
        activeTrip = null;
        activeVisit = null;
        anchor = null;
        firstMoving = null;
        fixCount = 0;
    }

    private static void insertFix(SQLiteDatabase db, String id, Fix fix) {
        ContentValues row = values(fix.point);
        row.put("trip", id);
        row.put("time", fix.time);
        row.put("accuracy", fix.accuracy);
        if (Double.isFinite(fix.speed)) row.put("speed", fix.speed);
        if (Double.isFinite(fix.altitude)) row.put("altitude", fix.altitude);
        db.insertOrThrow("fixes", null, row);
    }

    private static void insertVisit(SQLiteDatabase db, Visit visit) {
        ContentValues row = values(visit.point);
        row.put("id", visit.id);
        row.put("arrival", visit.arrival);
        row.put("departure", visit.departure);
        row.put("name", visit.name);
        row.put("driving", visit.driving);
        db.insertOrThrow("visits", null, row);
    }

    private static void insertPlace(SQLiteDatabase db, Place place) {
        ContentValues row = values(place.point);
        row.put("id", place.id);
        row.put("name", place.name);
        db.insertWithOnConflict("places", null, row, SQLiteDatabase.CONFLICT_REPLACE);
    }

    private static ContentValues values(ParkingMemory.Point point) {
        ContentValues row = new ContentValues();
        row.put("lat", point.latitude());
        row.put("lon", point.longitude());
        return row;
    }

    private static double optional(Cursor cursor, int column) {
        return cursor.isNull(column) ? Double.NaN : cursor.getDouble(column);
    }

    private static ParkingMemory.Point point(Cursor cursor, int column) {
        return new ParkingMemory.Point(cursor.getDouble(column), cursor.getDouble(column + 1));
    }

    static double meters(ParkingMemory.Point a, ParkingMemory.Point b) {
        double latitude = Math.toRadians(b.latitude() - a.latitude());
        double longitude = Math.toRadians(b.longitude() - a.longitude());
        double x = Math.sin(latitude / 2), y = Math.sin(longitude / 2);
        return 12_742_000 * Math.asin(Math.sqrt(Math.min(1, x * x +
            Math.cos(Math.toRadians(a.latitude())) * Math.cos(Math.toRadians(b.latitude())) * y * y)));
    }
}
