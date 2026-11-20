package com.gorilla.leading;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.GestureDetector;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;

import java.util.List;
import java.util.BitSet;
import java.util.Objects;
import java.util.function.Consumer;

final class StreetMap extends View {
    private static final double MIN_ZOOM = 3, MAX_ZOOM = 19;
    private static final double MERCATOR_LIMIT = 85.05112878;
    private static final ColorMatrixColorFilter NIGHT = new ColorMatrixColorFilter(new ColorMatrix(new float[]{
        -.68f, 0, 0, 0, 186, 0, -.65f, 0, 0, 199, 0, 0, -.60f, 0, 201, 0, 0, 0, 1, 0
    }));

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final RectF destination = new RectF();
    private final Rect source = new Rect();
    private final MapTiles tiles;
    private GoogleBaseMap google;
    private final Runnable settle = this::requestTiles;
    private final ScaleGestureDetector scale;
    private final GestureDetector gestures;
    private final float density;
    private final Consumer<ParkingMemory.Point> selection;
    private final Consumer<Boolean> tileStatus;

    private double x = x(114.165);
    private double y = y(22.318);
    private double zoom = 13.3;
    interface BoundaryEdits { void change(int index, ParkingMemory.Point point, boolean insert); }
    private List<ParkingMemory.Point> parkingBoundary = List.of();
    private List<ParkingMemory.Point> boundaryDraft = List.of();
    private BoundaryEdits boundaryEdits;
    private int movingVertex = -1;
    private ParkingMemory.Point vertexPreview;
    private ParkingMemory.Point routeStop;
    private String imageryLabels = "en";
    private double bearing, cos = 1, sin;
    private boolean satellite;
    private Runnable interaction;
    private ParkingMemory.Point location, parking, selected;
    private boolean dark, active, touched, hadScale, hasTiles;
    private float lastFocusX, lastFocusY;
    private ValueAnimator animation;
    private Runnable onBlankTap;
    private List<List<ParkingMemory.Point>> traces = List.of();
    private final Path stroke = new Path();
    private ParkingMemory.Point playbackPoint;
    private List<MapCatalog.Site> sites = List.of();
    private Consumer<MapCatalog.Site> onSite;
    private final BitSet occupiedMarkerCells = new BitSet();

    StreetMap(Context context, Consumer<ParkingMemory.Point> selection, Consumer<Boolean> tileStatus) {
        super(context);
        density = getResources().getDisplayMetrics().density;
        this.selection = selection;
        this.tileStatus = tileStatus;
        tiles = new MapTiles(context, this::tileCompleted);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        scale = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override public boolean onScaleBegin(ScaleGestureDetector detector) {
                hadScale = true;
                lastFocusX = detector.getFocusX();
                lastFocusY = detector.getFocusY();
                return true;
            }
            @Override public boolean onScale(ScaleGestureDetector detector) {
                float nextX = detector.getFocusX(), nextY = detector.getFocusY();
                move(lastFocusX - nextX, lastFocusY - nextY);
                zoomAt(zoom + Math.log(detector.getScaleFactor()) / Math.log(2), nextX, nextY);
                lastFocusX = nextX;
                lastFocusY = nextY;
                return true;
            }
        });
        scale.setQuickScaleEnabled(false);
        gestures = new GestureDetector(context, new GestureDetector.SimpleOnGestureListener() {
            @Override public boolean onDown(MotionEvent event) { return true; }
            @Override public boolean onScroll(MotionEvent start, MotionEvent end, float dx, float dy) {
                if (!hadScale) move(dx, dy);
                return true;
            }
            @Override public boolean onDoubleTap(MotionEvent event) {
                animateZoom(1, event.getX(), event.getY());
                return true;
            }
            @Override public void onLongPress(MotionEvent event) {
                if (!hadScale && boundaryEdits == null) pick(event.getX(), event.getY());
            }
            @Override public boolean onSingleTapConfirmed(MotionEvent event) {
                float px = localX(event.getX(), event.getY()), py = localY(event.getX(), event.getY());
                if (boundaryEdits != null) {
                    insertAtEdge(px, py);
                    return true;
                }
                if (parking != null && hit(parking, px, py)) selection.accept(parking);
                else {
                    MapCatalog.Site site = siteAt(px, py);
                    if (site != null && onSite != null) onSite.accept(site);
                    else if (selected != null) selection.accept(null);
                    else if (onBlankTap != null) onBlankTap.run();
                }
                performClick();
                return true;
            }
        });
    }

    void onBlankTap(Runnable action) { onBlankTap = action; }

    void onInteraction(Runnable action) { interaction = action; }

    static boolean satelliteAvailable() {
        String url = BuildConfig.SATELLITE_TILE_URL;
        return BuildConfig.GOOGLE_MAPS_CONFIGURED || (url.startsWith("https://") && url.contains("{z}") && url.contains("{x}") && url.contains("{y}")
            && (BuildConfig.LANDSD_IMAGERY || !BuildConfig.SATELLITE_ATTRIBUTION.isBlank()));
    }

    void mountBase(FrameLayout parent, Runnable providerChanged) {
        google = GoogleBaseMap.create(parent, () -> {
            removeCallbacks(settle);
            tiles.cancelViewport();
            providerChanged.run();
            invalidate();
        });
        syncGoogle();
    }

    boolean googleVisible() { return google != null && google.ready(); }

    void lowMemory() { if (google != null) google.lowMemory(); }

    private void syncGoogle() {
        if (google != null) google.camera(centerPoint(), zoom, bearing, satellite);
    }

    void parkingBoundary(List<ParkingMemory.Point> boundary) {
        if (boundary.equals(parkingBoundary)) return;
        parkingBoundary = boundary;
        invalidate();
    }

    void routeStop(ParkingMemory.Point point) { routeStop = point; invalidate(); }

    void imageryLabels(String language) { imageryLabels = language; }

    private boolean labelsAvailable(MapTiles.Tile tile) {
        if (!BuildConfig.LANDSD_IMAGERY || !tile.satellite() || tile.zoom() < 10) return false;
        double divisor = 1 << tile.zoom();
        double minLon = tile.x() / divisor * 360 - 180, maxLon = (tile.x() + 1) / divisor * 360 - 180;
        return minLon < 114.56 && maxLon > 113.79 && latitude(tile.y() / divisor) > 22.10
            && latitude((tile.y() + 1) / divisor) < 22.59;
    }

    void boundaryEditor(List<ParkingMemory.Point> vertices, BoundaryEdits edits) {
        boundaryDraft = List.copyOf(vertices);
        boundaryEdits = edits;
        invalidate();
    }

    private void insertAtEdge(float px, float py) {
        if (boundaryDraft.size() < 2 || boundaryDraft.size() >= ParkingArea.MAX_VERTICES) return;
        int edges = boundaryDraft.size() > 2 ? boundaryDraft.size() : 1;
        for (int i = 0; i < edges; i++) {
            var a = boundaryDraft.get(i);
            var b = boundaryDraft.get((i + 1) % boundaryDraft.size());
            float mx = (markerX(a) + markerX(b)) / 2;
            float my = (markerY(a) + markerY(b)) / 2;
            if (Math.hypot(mx - px, my - py) > 15 * density) continue;
            double lon = Math.IEEEremainder(a.longitude() + Math.IEEEremainder(b.longitude() - a.longitude(), 360) / 2, 360);
            boundaryEdits.change(i + 1, new ParkingMemory.Point((a.latitude() + b.latitude()) / 2, lon), true);
            return;
        }
    }

    void satellite(boolean enabled) {
        if (satellite == enabled) return;
        satellite = enabled;
        changed();
    }

    void heading(double angle) {
        double difference = (angle - bearing + 540) % 360 - 180;
        if (Math.abs(difference) < 2 && angle != 0) return;
        if (bearing == angle) return;
        bearing = angle;
        cos = Math.cos(Math.toRadians(angle));
        sin = Math.sin(Math.toRadians(angle));
        syncGoogle();
        invalidate();
        queueTiles();
    }

    void lines(List<List<ParkingMemory.Point>> traces, ParkingMemory.Point playbackPoint) {
        this.traces = traces;
        this.playbackPoint = playbackPoint;
        invalidate();
    }

    void playhead(ParkingMemory.Point point, boolean follow) {
        playbackPoint = point;
        if (follow) {
            x = x(point.longitude());
            y = y(point.latitude());
            changed();
        } else invalidate();
    }

    void fit(List<ParkingMemory.Point> points) {
        if (points.isEmpty()) return;
        post(() -> {
            double minX = Double.POSITIVE_INFINITY, minY = Double.POSITIVE_INFINITY;
            double maxX = Double.NEGATIVE_INFINITY, maxY = Double.NEGATIVE_INFINITY;
            double startX = x(points.get(0).longitude());
            for (ParkingMemory.Point point : points) {
                double dx = x(point.longitude()) - startX;
                dx -= Math.rint(dx);
                double py = y(point.latitude());
                minX = Math.min(minX, dx);
                maxX = Math.max(maxX, dx);
                minY = Math.min(minY, py);
                maxY = Math.max(maxY, py);
            }
            double wx = (getWidth() - 64 * density) / Math.max(maxX - minX, .000001);
            double wy = (getHeight() - 64 * density) / Math.max(maxY - minY, .000001);
            zoom = clampZoom(Math.log(Math.max(1, Math.min(wx, wy)) / (256 * density)) / Math.log(2));
            x = wrap(startX + (minX + maxX) / 2);
            y = (minY + maxY) / 2;
            changed();
        });
    }

    void sites(List<MapCatalog.Site> sites, Consumer<MapCatalog.Site> onSite) {
        this.sites = sites;
        this.onSite = onSite;
        invalidate();
    }

    ParkingMemory.Point centerPoint() {
        return new ParkingMemory.Point(latitude(y), x * 360 - 180);
    }

    double zoomLevel() { return zoom; }

    private MapCatalog.Site siteAt(float px, float py) {
        MapCatalog.Site winner = null;
        float best = 24 * density;
        for (MapCatalog.Site site : sites) {
            float distance = (float) Math.hypot(markerX(site.point()) - px, markerY(site.point()) - py);
            if (distance < best) {
                best = distance;
                winner = site;
            }
        }
        return winner;
    }

    void active(boolean visible) {
        if (active == visible) return;
        active = visible;
        if (google != null) google.active(visible);
        if (visible) queueTiles();
        else {
            removeCallbacks(settle);
            tiles.cancelViewport();
            if (animation != null) animation.cancel();
            touched = false;
        }
    }

    void close() {
        active(false);
        if (google != null) google.close();
        tiles.close();
    }

    void appearance(boolean dark) {
        this.dark = dark;
        invalidate();
    }

    void markers(ParkingMemory.Point location, ParkingMemory.Point parking, ParkingMemory.Point selected) {
        if (Objects.equals(this.location, location) && Objects.equals(this.parking, parking)
                && Objects.equals(this.selected, selected)) return;
        this.location = location;
        this.parking = parking;
        this.selected = selected;
        invalidate();
    }

    void center(ParkingMemory.Point point, double newZoom) {
        if (animation != null) animation.cancel();
        x = x(point.longitude());
        y = y(point.latitude());
        zoom = newZoom;
        changed();
    }

    void followPoint(ParkingMemory.Point point, boolean soft) {
        if (touched || (animation != null && animation.isRunning())) return;
        double nextX = x(point.longitude()), nextY = y(point.latitude());
        double dx = nextX - x;
        if (dx > .5) dx -= 1;
        else if (dx < -.5) dx += 1;
        double dy = nextY - y;
        if (Math.abs(dx) * size() < 2 && Math.abs(dy) * size() < 2) return;
        if (!soft || !active || !ValueAnimator.areAnimatorsEnabled() || Math.hypot(dx, dy) * size() > 300) {
            x = nextX;
            y = nextY;
            changed();
            return;
        }
        double startX = x, startY = y, travelX = dx;
        animation = ValueAnimator.ofFloat(0, 1);
        animation.setDuration(280);
        animation.setInterpolator(new DecelerateInterpolator());
        animation.addUpdateListener(frame -> {
            float progress = (float) frame.getAnimatedValue();
            x = wrap(startX + travelX * progress);
            y = startY + dy * progress;
            changed();
        });
        animation.start();
    }

    void zoomBy(int difference) { animateZoom(difference, getWidth() / 2f, getHeight() / 2f); }

    private void animateZoom(int difference, float px, float py) {
        if (animation != null) animation.cancel();
        animation = ValueAnimator.ofFloat((float) zoom, (float) clampZoom(zoom + difference));
        animation.setDuration(210);
        animation.setInterpolator(new DecelerateInterpolator());
        animation.addUpdateListener(a -> zoomAt((float) a.getAnimatedValue(), px, py));
        animation.start();
    }

    private void pick(float px, float py) {
        selection.accept(pointAt(px, py));
    }

    private ParkingMemory.Point pointAt(float px, float py) {
        double world = size();
        double normalizedX = wrap(x + (localX(px, py) - getWidth() / 2.0) / world);
        double normalizedY = clampY(y + (localY(px, py) - getHeight() / 2.0) / world);
        return new ParkingMemory.Point(latitude(normalizedY), normalizedX * 360 - 180);
    }

    private boolean hit(ParkingMemory.Point point, float px, float py) {
        return Math.hypot(markerX(point) - px, markerY(point) - py) <= 24 * density;
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (boundaryEdits != null && handleBoundaryDrag(event)) return true;
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            touched = true;
            if (interaction != null) interaction.run();
            hadScale = false;
            if (animation != null) animation.cancel();
            tiles.cancelViewport();
        }
        scale.onTouchEvent(event);
        gestures.onTouchEvent(event);
        if (event.getActionMasked() == MotionEvent.ACTION_UP || event.getActionMasked() == MotionEvent.ACTION_CANCEL) {
            touched = false;
            queueTiles();
        }
        return true;
    }

    private boolean handleBoundaryDrag(MotionEvent event) {
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_DOWN) {
            float px = localX(event.getX(), event.getY()), py = localY(event.getX(), event.getY());
            for (int i = 0; i < boundaryDraft.size(); i++) {
                var point = boundaryDraft.get(i);
                if (Math.hypot(markerX(point) - px, markerY(point) - py) > 15 * density) continue;
                movingVertex = i;
                vertexPreview = point;
                getParent().requestDisallowInterceptTouchEvent(true);
                return true;
            }
        }
        if (movingVertex < 0) return false;
        if (action == MotionEvent.ACTION_MOVE) vertexPreview = pointAt(event.getX(), event.getY());
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            int index = movingVertex;
            var point = vertexPreview;
            movingVertex = -1;
            vertexPreview = null;
            if (action == MotionEvent.ACTION_UP && !point.equals(boundaryDraft.get(index))) boundaryEdits.change(index, point, false);
        }
        invalidate();
        return true;
    }

    @Override public boolean performClick() { super.performClick(); return true; }

    private void move(float dx, float dy) {
        double size = size();
        x = wrap(x + (cos * dx - sin * dy) / size);
        y = clampY(y + (sin * dx + cos * dy) / size);
        changed();
    }

    private void zoomAt(double newZoom, float px, float py) {
        double oldSize = size();
        zoom = clampZoom(newZoom);
        double change = 1 / oldSize - 1 / size();
        x = wrap(x + (localX(px, py) - getWidth() / 2.0) * change);
        y = clampY(y + (localY(px, py) - getHeight() / 2.0) * change);
        changed();
    }

    private void changed() {
        syncGoogle();
        tiles.cancelViewport();
        invalidate();
        queueTiles();
    }

    private void queueTiles() {
        removeCallbacks(settle);
        if (active && !touched && !googleVisible()) postDelayed(settle, 140);
    }

    private void requestTiles() {
        if (!active || touched || googleVisible() || getWidth() == 0 || getHeight() == 0) return;
        visitTiles((tile, left, top, width) -> tiles.request(tile));
        if (satellite && BuildConfig.LANDSD_IMAGERY) visitTiles((tile, left, top, width) -> {
            if (labelsAvailable(tile)) tiles.request(tile.labels(imageryLabels));
        });
    }

    private void tileCompleted() {
        post(() -> {
            if (!active) return;
            invalidate();
            if (!touched) queueTiles();
        });
    }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) { changed(); }

    @Override protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        boolean nativeBase = googleVisible();
        if (!nativeBase) canvas.drawColor(satellite || dark ? 0xff202832 : 0xffe4e9e8);
        int save = canvas.save();
        if (bearing != 0) canvas.rotate((float) -bearing, getWidth() / 2f, getHeight() / 2f);
        boolean drawn = nativeBase || drawRaster(canvas);
        if (hasTiles != drawn) {
            hasTiles = drawn;
            post(() -> tileStatus.accept(hasTiles));
        }
        drawTraces(canvas);
        drawParkingBoundary(canvas);
        boolean selectedSite = drawSites(canvas);
        marker(canvas, location, 0xff246bfd, null);
        marker(canvas, parking, 0xffdf6b2a, "P");
        marker(canvas, routeStop, 0xff246bfd, "1");
        marker(canvas, playbackPoint, 0xff246bfd, null);
        if (selected != null && !selected.equals(parking) && !selectedSite) marker(canvas, selected, 0xff344960, "+");
        canvas.restoreToCount(save);
        if (boundaryEdits != null) {
            float cx = getWidth() / 2f, cy = getHeight() / 2f, arm = 12 * density;
            paint.setStrokeWidth(4 * density);
            paint.setColor(0xff182230);
            canvas.drawLine(cx - arm, cy, cx + arm, cy, paint);
            canvas.drawLine(cx, cy - arm, cx, cy + arm, paint);
            paint.setStrokeWidth(2 * density);
            paint.setColor(0xffffffff);
            canvas.drawLine(cx - arm, cy, cx + arm, cy, paint);
            canvas.drawLine(cx, cy - arm, cx, cy + arm, paint);
        }
    }

    private boolean drawRaster(Canvas canvas) {
        boolean[] drawn = {false};
        paint.setColorFilter(dark && !satellite ? NIGHT : null);
        visitTiles((tile, left, top, width) -> {
            Bitmap bitmap = tiles.get(tile);
            destination.set(left, top, left + width + .5f, top + width + .5f);
            if (bitmap != null) {
                canvas.drawBitmap(bitmap, null, destination, paint);
                if (labelsAvailable(tile)) {
                    Bitmap labels = tiles.get(tile.labels(imageryLabels));
                    if (labels != null) canvas.drawBitmap(labels, null, destination, paint);
                }
                drawn[0] = true;
                return;
            }
            for (int shift = 1; shift <= 3 && tile.zoom() - shift >= MIN_ZOOM; shift++) {
                bitmap = tiles.get(new MapTiles.Tile(tile.zoom() - shift, tile.x() >> shift, tile.y() >> shift, tile.satellite()));
                if (bitmap == null) continue;
                int span = 256 >> shift;
                int mask = (1 << shift) - 1;
                int sx = (tile.x() & mask) * span, sy = (tile.y() & mask) * span;
                source.set(sx, sy, sx + span, sy + span);
                canvas.drawBitmap(bitmap, source, destination, paint);
                drawn[0] = true;
                break;
            }
        });
        paint.setColorFilter(null);
        return drawn[0];
    }

    private ParkingMemory.Point draftPoint(int index) {
        return index == movingVertex ? vertexPreview : boundaryDraft.get(index);
    }

    private void drawParkingBoundary(Canvas canvas) {
        boolean editing = boundaryEdits != null;
        List<ParkingMemory.Point> points = editing ? boundaryDraft : parkingBoundary;
        if (points.isEmpty()) return;
        stroke.reset();
        for (int i = 0; i < points.size(); i++) {
            var point = editing ? draftPoint(i) : points.get(i);
            if (i == 0) stroke.moveTo(markerX(point), markerY(point));
            else stroke.lineTo(markerX(point), markerY(point));
        }
        if (points.size() > 2) {
            stroke.close();
            paint.setColor(0x364a9af5);
            canvas.drawPath(stroke, paint);
        }
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(3 * density);
        paint.setColor(0xff4a9af5);
        canvas.drawPath(stroke, paint);
        paint.setStyle(Paint.Style.FILL);
        if (!editing) return;
        for (int i = 0; i < points.size(); i++) {
            var a = draftPoint(i);
            float ax = markerX(a), ay = markerY(a);
            paint.setColor(0xffffffff);
            canvas.drawCircle(ax, ay, 9 * density, paint);
            paint.setColor(0xff246bfd);
            canvas.drawCircle(ax, ay, 6 * density, paint);
            if (points.size() > 2 || (points.size() == 2 && i == 0)) {
                var b = draftPoint((i + 1) % points.size());
                paint.setColor(0xffedf5ff);
                canvas.drawCircle((ax + markerX(b)) / 2, (ay + markerY(b)) / 2, 4 * density, paint);
            }
        }
    }

    private void drawTraces(Canvas canvas) {
        if (traces.isEmpty()) return;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
        stroke.reset();
        for (List<ParkingMemory.Point> line : traces) {
            boolean first = true;
            float last = 0;
            for (ParkingMemory.Point point : line) {
                float px = markerX(point), py = markerY(point);
                if (first || Math.abs(px - last) > size() / 2) stroke.moveTo(px, py);
                else stroke.lineTo(px, py);
                first = false;
                last = px;
            }
        }
        paint.setColor(0xfff7f9ff);
        paint.setStrokeWidth(8 * density);
        canvas.drawPath(stroke, paint);
        paint.setColor(0xff246bfd);
        paint.setStrokeWidth(5 * density);
        canvas.drawPath(stroke, paint);
        paint.setStyle(Paint.Style.FILL);
    }

    private boolean drawSites(Canvas canvas) {
        occupiedMarkerCells.clear();
        boolean selectedSite = false;
        float cell = 34 * density;
        int columns = (int) (getWidth() / cell) + 1;
        for (MapCatalog.Site site : sites) {
            if (site.point().equals(selected)) {
                selectedSite = true;
                continue;
            }
            float px = markerX(site.point()), py = markerY(site.point());
            if (bearing != 0) {
                float cx = getWidth() / 2f, cy = getHeight() / 2f;
                float sx = (float) (cx + cos * (px - cx) + sin * (py - cy));
                float sy = (float) (cy - sin * (px - cx) + cos * (py - cy));
                if (sx >= 0 && sy >= 0 && sx < getWidth() && sy < getHeight()) marker(canvas, px, py, site.color(), site.glyph());
                continue;
            }
            if (px < 0 || py < 0 || px >= getWidth() || py >= getHeight()) continue;
            int index = (int) (py / cell) * columns + (int) (px / cell);
            if (!occupiedMarkerCells.get(index)) {
                occupiedMarkerCells.set(index);
                marker(canvas, px, py, site.color(), site.glyph());
            }
        }
        if (selectedSite) {
            for (MapCatalog.Site site : sites) {
                if (site.point().equals(selected)) {
                    marker(canvas, selected, site.color(), site.glyph());
                    break;
                }
            }
        }
        return selectedSite;
    }

    private void marker(Canvas canvas, ParkingMemory.Point point, int color, String label) {
        if (point != null) marker(canvas, markerX(point), markerY(point), color, label);
    }

    private void marker(Canvas canvas, float px, float py, int color, String label) {
        float radius = (label == null ? 7 : 14) * density;
        paint.setColor(0xfff9fbff);
        canvas.drawCircle(px, py, radius + 2 * density, paint);
        paint.setColor(color);
        canvas.drawCircle(px, py, radius, paint);
        if (label == null) return;
        paint.setColor(0xffffffff);
        paint.setTextSize(16 * density);
        paint.setTextAlign(Paint.Align.CENTER);
        canvas.drawText(label, px, py - (paint.ascent() + paint.descent()) / 2, paint);
    }

    private float markerX(ParkingMemory.Point point) {
        double offset = x(point.longitude()) - x;
        return (float) ((offset - Math.rint(offset)) * size() + getWidth() / 2.0);
    }

    private float markerY(ParkingMemory.Point point) {
        return (float) ((y(point.latitude()) - y) * size() + getHeight() / 2.0);
    }

    private interface TileVisitor { void accept(MapTiles.Tile tile, float left, float top, float width); }

    private void visitTiles(TileVisitor visitor) {
        int z = (int) Math.floor(zoom);
        int n = 1 << z;
        double tileWidth = size() / n;
        double width = getWidth(), height = getHeight();
        double drawWidth = Math.abs(cos) * width + Math.abs(sin) * height;
        double drawHeight = Math.abs(sin) * width + Math.abs(cos) * height;
        double left = x * n - drawWidth / (2 * tileWidth);
        double top = y * n - drawHeight / (2 * tileWidth);
        int endX = (int) Math.ceil(left + drawWidth / tileWidth);
        int endY = Math.min(n, (int) Math.ceil(top + drawHeight / tileWidth));
        for (int ty = Math.max(0, (int) Math.floor(top)); ty < endY; ty++) {
            for (int tx = (int) Math.floor(left); tx < endX; tx++) {
                visitor.accept(new MapTiles.Tile(z, Math.floorMod(tx, n), ty, satellite),
                    (float) ((tx - left) * tileWidth - (drawWidth - width) / 2),
                    (float) ((ty - top) * tileWidth - (drawHeight - height) / 2), (float) tileWidth);
            }
        }
    }

    private float localX(float px, float py) {
        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        return (float) (cx + cos * (px - cx) - sin * (py - cy));
    }

    private float localY(float px, float py) {
        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        return (float) (cy + sin * (px - cx) + cos * (py - cy));
    }

    private double size() { return 256 * density * Math.pow(2, zoom); }
    private static double x(double lon) { return (lon + 180) / 360; }
    private static double y(double lat) {
        double r = Math.toRadians(Math.max(-MERCATOR_LIMIT, Math.min(MERCATOR_LIMIT, lat)));
        return (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2;
    }
    private static double latitude(double y) { return Math.toDegrees(Math.atan(Math.sinh(Math.PI * (1 - 2 * y)))); }
    private static double clampZoom(double value) { return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, value)); }
    private static double clampY(double value) { return Math.max(0, Math.min(1, value)); }
    private static double wrap(double value) { return value - Math.floor(value); }
}
