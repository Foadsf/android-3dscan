package io.github.foadsf.scan3d;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Process;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.io.File;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Entry point. {@code am start -n io.github.foadsf.scan3d/.ScanActivity --es action scan --es run_id R ...}
 * runs one action headlessly and writes report_R.json; without an action it shows a minimal UI.
 */
public class ScanActivity extends Activity {
    private static final int REQ_CAMERA = 1;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private TextView status;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        buildUi();
        if (state == null) handle(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handle(intent);
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        worker.shutdown(); // a running action finishes (and writes its report) in the background
    }

    private void handle(Intent intent) {
        ScanParams p = ScanParams.fromIntent(intent);
        if ("ui".equals(p.action)) {
            if (Build.VERSION.SDK_INT >= 23 && !hasCamera()) {
                requestPermissions(new String[] {Manifest.permission.CAMERA}, REQ_CAMERA);
            }
            say("ready");
        } else {
            execute(p);
        }
    }

    private boolean hasCamera() {
        return checkPermission(Manifest.permission.CAMERA, Process.myPid(), Process.myUid())
                == PackageManager.PERMISSION_GRANTED;
    }

    private void execute(final ScanParams p) {
        say(p.action + " " + p.runId + " running");
        final Context app = getApplicationContext();
        final File dir = filesDir();
        worker.execute(new Runnable() {
            @Override public void run() {
                String st = new ScanRunner(app, dir).run(p).optString("status");
                say(p.action + " " + p.runId + " " + st);
            }
        });
    }

    private File filesDir() {
        File d = getExternalFilesDir(null);
        return d != null ? d : getFilesDir();
    }

    private void buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        int pad = (int) (16 * getResources().getDisplayMetrics().density);
        root.setPadding(pad, pad, pad, pad);
        status = new TextView(this);
        status.setTextSize(18);
        Button go = new Button(this);
        go.setText("Scan 5 s");
        go.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) {
                Intent i = new Intent().putExtra("action", "scan").putExtra("duration_ms", 5000);
                execute(ScanParams.fromIntent(i));
            }
        });
        root.addView(status);
        root.addView(go);
        setContentView(root);
    }

    private void say(final String text) {
        runOnUiThread(new Runnable() {
            @Override public void run() { status.setText(text); }
        });
    }
}
