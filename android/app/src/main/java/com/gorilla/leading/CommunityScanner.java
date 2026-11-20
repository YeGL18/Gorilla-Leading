package com.gorilla.leading;

import android.Manifest;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.ImageDecoder;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.annotation.OptIn;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ExperimentalGetImage;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.Preview;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.camera.view.PreviewView;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import java.util.function.Consumer;

final class CommunityScanner implements AutoCloseable {
    private static final int LIVE_RESULT_MS = 4_000;
    private static final int FRAME_INTERVAL_MS = 250;
    private static final int PHOTO_EDGE_LIMIT = 1_920;

    private final MainActivity activity;
    private final DrivingHome home;
    private final Consumer<String> selected;
    private final LinearLayout panel, placeholder, candidates;
    private final FrameLayout window;
    private final PreviewView viewfinder;
    private final ImageView photo;
    private final TextView hint;
    private final Button cameraAction, returnToLive;
    private final HorizontalScrollView resultStrip;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, Long> seen = new LinkedHashMap<>();
    private final Runnable expiry = this::expire;
    private ProcessCameraProvider provider;
    private Preview preview;
    private ImageAnalysis analysis;
    private TextRecognizer recognizer;
    private List<String> rendered = List.of();
    private volatile int cameraGeneration;
    private volatile boolean processing;
    private long lastFrame;
    private int photoGeneration;
    private boolean visible, onboarded, opening, streaming, cameraFailed, showingPhoto, closed;

    CommunityScanner(MainActivity activity, DrivingHome home, Consumer<String> selected, Runnable cameraRequest) {
        this.activity = activity;
        this.home = home;
        this.selected = selected;
        panel = home.column();
        window = new FrameLayout(activity);
        window.setBackground(Ui.round(dp(24), home.dark() ? 0xff24262d : 0xffe6e7ee));
        window.setClipToOutline(true);
        panel.addView(window, new LinearLayout.LayoutParams(-1, -2));
        window.getLayoutParams().height = dp(Math.max(160,
            Math.min(550, activity.getResources().getConfiguration().screenHeightDp - 260)));

        viewfinder = new PreviewView(activity);
        viewfinder.setImplementationMode(PreviewView.ImplementationMode.COMPATIBLE);
        viewfinder.setScaleType(PreviewView.ScaleType.FILL_CENTER);
        viewfinder.setKeepScreenOn(false);
        viewfinder.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        window.addView(viewfinder, new FrameLayout.LayoutParams(-1, -1));
        viewfinder.setVisibility(View.INVISIBLE);

        photo = new ImageView(activity);
        photo.setBackgroundColor(Color.BLACK);
        photo.setScaleType(ImageView.ScaleType.FIT_CENTER);
        photo.setContentDescription(home.tr("車牌相片", "Plate photo"));
        window.addView(photo, new FrameLayout.LayoutParams(-1, -1));
        photo.setVisibility(View.GONE);

        placeholder = home.column();
        placeholder.setGravity(Gravity.CENTER);
        placeholder.setPadding(dp(16), dp(8), dp(16), dp(8));
        window.addView(placeholder, new FrameLayout.LayoutParams(-1, -1));
        ImageView icon = new ImageView(activity);
        icon.setImageDrawable(Ui.icon(activity, R.drawable.ic_scan, home.dark() ? 0xffd6deef : 0xff435264));
        icon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        placeholder.addView(icon, new LinearLayout.LayoutParams(dp(36), dp(36)));
        TextView title = home.label(home.tr("掃描車牌", "Scan number plate"), 19, true);
        title.setGravity(Gravity.CENTER);
        title.setPadding(0, dp(6), 0, dp(6));
        placeholder.addView(title);
        cameraAction = home.control(home.tr("啟用相機", "Enable camera"), () -> {
            if (cameraFailed) {
                cameraFailed = false;
                updateCamera();
            } else cameraRequest.run();
        });
        placeholder.addView(cameraAction, new LinearLayout.LayoutParams(-2, dp(46)));

        hint = home.label("", 13, false);
        hint.setGravity(Gravity.CENTER);
        hint.setPadding(dp(12), dp(8), dp(12), dp(8));
        hint.setBackground(Ui.round(dp(14), home.dark() ? 0xea252730 : 0xeeffffff));
        var caption = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        caption.setMargins(dp(10), 0, dp(10), dp(10));
        window.addView(hint, caption);

        resultStrip = new HorizontalScrollView(activity);
        resultStrip.setHorizontalScrollBarEnabled(false);
        candidates = home.row();
        candidates.setPadding(0, dp(8), 0, 0);
        resultStrip.addView(candidates);
        panel.addView(resultStrip);
        resultStrip.setVisibility(View.GONE);

        returnToLive = home.control(home.tr("返回即時掃描", "Return to live scanning"), this::clearPhoto);
        var backLayout = new LinearLayout.LayoutParams(-2, dp(46));
        backLayout.gravity = Gravity.CENTER_HORIZONTAL;
        backLayout.topMargin = dp(8);
        panel.addView(returnToLive, backLayout);
        returnToLive.setVisibility(View.GONE);
        updateCamera();
    }

    View view() { return panel; }

    boolean hasCameraAccess() {
        return activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED;
    }

    void show(boolean visible, boolean onboarded) {
        this.visible = visible;
        this.onboarded = onboarded;
        updateCamera();
    }

    private void updateCamera() {
        if (closed) return;
        if (showingPhoto) {
            stopCamera();
            return;
        }
        boolean enabled = visible && onboarded && hasCameraAccess();
        if (enabled && !cameraFailed) {
            placeholder.setVisibility(View.GONE);
            viewfinder.setVisibility(View.VISIBLE);
            if (!opening && !streaming) startCamera();
        } else {
            stopCamera();
            viewfinder.setVisibility(View.INVISIBLE);
            placeholder.setVisibility(View.VISIBLE);
            if (!onboarded) {
                cameraAction.setText(home.tr("開始掃描", "Start scanning"));
                setHint("");
            } else if (cameraFailed) {
                cameraAction.setText(home.tr("重試即時掃描", "Retry live scanning"));
                setHint(home.tr("相機暫時未能啟動，可手動輸入。", "Camera unavailable. You can enter a plate manually."));
            } else {
                cameraAction.setText(home.tr("啟用相機", "Enable camera"));
                setHint(home.tr("可授權相機，亦可手動輸入。", "Allow camera access or enter a plate manually."));
            }
        }
        hint.setVisibility(hint.length() == 0 ? View.GONE : View.VISIBLE);
    }

    private void startCamera() {
        opening = true;
        int generation = ++cameraGeneration;
        setHint(home.tr("對準完整車牌。", "Frame the whole plate."));
        var future = ProcessCameraProvider.getInstance(activity);
        future.addListener(() -> {
            if (generation != cameraGeneration || closed) return;
            try {
                provider = future.get();
                if (!provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) {
                    cameraFailed = true;
                    updateCamera();
                    return;
                }
                preview = new Preview.Builder().build();
                preview.setSurfaceProvider(viewfinder.getSurfaceProvider());
                analysis = new ImageAnalysis.Builder()
                    .setTargetResolution(new android.util.Size(1280, 720))
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build();
                TextRecognizer engine = recognizer();
                analysis.setAnalyzer(worker, image -> analyseFrame(image, generation, engine));
                provider.bindToLifecycle(activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis);
                opening = false;
                streaming = true;
                main.postDelayed(expiry, 500);
            } catch (Exception error) {
                cameraFailed = true;
                updateCamera();
            }
        }, activity.getMainExecutor());
    }

    @OptIn(markerClass = ExperimentalGetImage.class)
    private void analyseFrame(ImageProxy proxy, int generation, TextRecognizer engine) {
        long now = SystemClock.elapsedRealtime();
        var image = proxy.getImage();
        if (generation != cameraGeneration || processing || now - lastFrame < FRAME_INTERVAL_MS || image == null) {
            proxy.close();
            return;
        }
        processing = true;
        lastFrame = now;
        try {
            var input = InputImage.fromMediaImage(image, proxy.getImageInfo().getRotationDegrees());
            engine.process(input).addOnSuccessListener(text -> {
                if (generation != cameraGeneration) return;
                long found = SystemClock.elapsedRealtime();
                for (String plate : extract(text)) seen.put(plate, found);
                renderRecent();
            }).addOnCompleteListener(Runnable::run, result -> {
                proxy.close();
                processing = false;
            });
        } catch (RuntimeException error) {
            proxy.close();
            processing = false;
        }
    }

    private void stopCamera() {
        if (!opening && !streaming) return;
        cameraGeneration++;
        opening = false;
        streaming = false;
        main.removeCallbacks(expiry);
        if (analysis != null) analysis.clearAnalyzer();
        if (provider != null && preview != null && analysis != null) provider.unbind(preview, analysis);
        preview = null;
        analysis = null;
        seen.clear();
        render(List.of());
    }

    void readPhoto(Uri uri, Runnable release) {
        stopCamera();
        showingPhoto = true;
        int generation = ++photoGeneration;
        placeholder.setVisibility(View.GONE);
        viewfinder.setVisibility(View.INVISIBLE);
        photo.setVisibility(View.VISIBLE);
        returnToLive.setVisibility(View.VISIBLE);
        returnToLive.setEnabled(false);
        hint.setVisibility(View.VISIBLE);
        setHint(home.tr("正在辨識相片…", "Reading the plate photo…"));
        TextRecognizer engine = recognizer();
        worker.execute(() -> {
            try {
                Bitmap bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(activity.getContentResolver(), uri),
                    (decoder, info, source) -> {
                        decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                        int edge = Math.max(info.getSize().getWidth(), info.getSize().getHeight());
                        if (edge > PHOTO_EDGE_LIMIT) {
                            double scale = (double) PHOTO_EDGE_LIMIT / edge;
                            decoder.setTargetSize(Math.max(1, (int) (info.getSize().getWidth() * scale)),
                                Math.max(1, (int) (info.getSize().getHeight() * scale)));
                        }
                    });
                activity.runOnUiThread(() -> {
                    if (closed || generation != photoGeneration) return;
                    photo.setImageBitmap(bitmap);
                    engine.process(InputImage.fromBitmap(bitmap, 0)).addOnCompleteListener(result -> {
                        if (!closed && generation == photoGeneration) {
                            finishPhoto(result.isSuccessful() ? extract(result.getResult()) : List.of());
                        }
                    });
                });
            } catch (IOException | RuntimeException error) {
                activity.runOnUiThread(() -> {
                    if (!closed && generation == photoGeneration) finishPhoto(List.of());
                });
            } finally {
                release.run();
            }
        });
    }

    private void finishPhoto(List<String> plates) {
        render(plates);
        setHint(plates.isEmpty()
            ? home.tr("讀唔到完整車牌，可重拍或手動輸入。", "No complete plate found. Retake the photo or enter it manually.")
            : home.tr("請揀選並核對車牌。", "Select and check the plate number."));
        returnToLive.setEnabled(true);
    }

    void clearPhoto() {
        if (!showingPhoto) return;
        showingPhoto = false;
        photoGeneration++;
        photo.setImageDrawable(null);
        photo.setVisibility(View.GONE);
        returnToLive.setVisibility(View.GONE);
        render(List.of());
        updateCamera();
    }

    private TextRecognizer recognizer() {
        if (recognizer == null) recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
        return recognizer;
    }

    private static List<String> extract(Text text) {
        List<Plate.Segment> segments = new ArrayList<>();
        for (Text.TextBlock block : text.getTextBlocks()) {
            for (Text.Line line : block.getLines()) {
                var bounds = line.getBoundingBox();
                if (bounds != null) segments.add(new Plate.Segment(line.getText(), bounds.left, bounds.top,
                    bounds.width(), bounds.height()));
            }
        }
        return Plate.candidates(segments);
    }

    private void expire() {
        renderRecent();
        if (streaming) main.postDelayed(expiry, 500);
    }

    private void renderRecent() {
        long now = SystemClock.elapsedRealtime();
        seen.entrySet().removeIf(entry -> now - entry.getValue() >= LIVE_RESULT_MS);
        render(seen.keySet().stream().limit(6).toList());
        setHint(rendered.isEmpty() ? home.tr("對準完整車牌。", "Frame the whole plate.")
            : home.tr("撳車牌結果確認。", "Tap a plate to confirm."));
    }

    private void render(List<String> plates) {
        if (rendered.equals(plates)) return;
        rendered = plates;
        candidates.removeAllViews();
        resultStrip.setVisibility(plates.isEmpty() ? View.GONE : View.VISIBLE);
        for (String plate : plates) {
            Button result = home.control(plate, home.tr("確認 ", "Confirm ") + plate, () -> selected.accept(plate));
            result.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            result.setTextColor(Color.WHITE);
            result.setBackground(Ui.ripple(dp(24), home.dark() ? 0xff25568f : 0xff196bb5));
            var layout = new LinearLayout.LayoutParams(-2, dp(48));
            layout.setMarginEnd(dp(8));
            candidates.addView(result, layout);
        }
    }

    @Override public void close() {
        closed = true;
        stopCamera();
        if (recognizer != null) recognizer.close();
        worker.shutdown();
    }

    private void setHint(String value) {
        if (!android.text.TextUtils.equals(hint.getText(), value)) hint.setText(value);
    }

    private int dp(int value) { return home.dp(value); }
}
