package com.gorilla.leading;

import android.graphics.Rect;

import androidx.window.layout.FoldingFeature;
import androidx.window.layout.WindowLayoutInfo;

record FoldLayout(Mode mode, int hingeStart, int hingeEnd) {
    enum Mode { COMPACT, INNER_PORTRAIT, INNER_LANDSCAPE, TABLETOP, BOOK }

    static final FoldLayout COMPACT = new FoldLayout(Mode.COMPACT, 0, 0);

    static FoldLayout resolve(WindowLayoutInfo features, int width, int height, float density) {
        if (features != null) for (var feature : features.getDisplayFeatures()) {
            if (!(feature instanceof FoldingFeature fold) || !fold.isSeparating()) continue;
            Rect bounds = fold.getBounds();
            if (fold.getOrientation() == FoldingFeature.Orientation.HORIZONTAL && bounds.top >= height / 4 && bounds.bottom <= height * 3 / 4) {
                return new FoldLayout(Mode.TABLETOP, bounds.top, bounds.bottom);
            }
            if (fold.getOrientation() == FoldingFeature.Orientation.VERTICAL && bounds.left >= width / 4 && bounds.right <= width * 3 / 4) {
                return new FoldLayout(Mode.BOOK, bounds.left, bounds.right);
            }
        }
        if (Math.min(width, height) < 560 * density) return COMPACT;
        return new FoldLayout(width > height ? Mode.INNER_LANDSCAPE : Mode.INNER_PORTRAIT, 0, 0);
    }

    boolean wide() { return mode != Mode.COMPACT; }
    boolean sideRail() { return wide() && !tabletop(); }
    boolean adjacent() { return mode == Mode.INNER_LANDSCAPE || mode == Mode.BOOK; }
    boolean leftRail() { return adjacent(); }
    boolean tabletop() { return mode == Mode.TABLETOP; }
    boolean book() { return mode == Mode.BOOK; }
}
