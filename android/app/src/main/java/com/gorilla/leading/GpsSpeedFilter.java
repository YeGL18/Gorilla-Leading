package com.gorilla.leading;

/** The velocity-aware Kalman filter used by the iOS speed display. */
final class GpsSpeedFilter {
    private long time = -1;
    private boolean haveVelocity;
    private double speed, velocity, variance = 1;

    double update(double measurement, long elapsedMillis) {
        if (time < 0 || elapsedMillis - time > 10_000) {
            reset();
            time = elapsedMillis;
            speed = measurement;
            return speed;
        }
        if (elapsedMillis <= time) return speed;
        double seconds = (elapsedMillis - time) / 1000.0;
        time = elapsedMillis;
        if (!haveVelocity) {
            velocity = (measurement - speed) / seconds;
            haveVelocity = true;
        }

        double predicted = speed + velocity * seconds;
        double predictedVariance = variance + 1.01;
        double gain = predictedVariance / (predictedVariance + .5);
        double innovation = measurement - predicted;
        speed = Math.max(0, predicted + gain * innovation);
        velocity += gain * innovation / Math.max(seconds, .1);
        variance = (1 - gain) * predictedVariance;
        return speed;
    }

    void reset() {
        time = -1;
        haveVelocity = false;
        variance = 1;
        velocity = 0;
    }
}
