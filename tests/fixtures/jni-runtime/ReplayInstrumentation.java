package org.tigrrev.jnifixture;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Context;
import android.os.Bundle;
import android.os.Process;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.nio.file.Paths;
import java.util.Base64;

public final class ReplayInstrumentation extends Instrumentation {
    @Override public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        Context context = getTargetContext();
        String libraryDir = context.getApplicationInfo().nativeLibraryDir;
        result.putString("fixture_package", context.getPackageName());
        result.putString("fixture_uid", Integer.toString(Process.myUid()));
        result.putString("fixture_library_dir", libraryDir);
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (PrintStream trace = new PrintStream(bytes, true, "UTF-8")) {
            String apk = context.getApplicationInfo().sourceDir;
            result.putString("fixture_apk_sha256", Example.sha256(Paths.get(apk)));
            Example.run(Paths.get(libraryDir, "libjni-bridge.so"), trace);
            result.putString("fixture_trace", Base64.getEncoder().encodeToString(bytes.toByteArray()));
            finish(Activity.RESULT_OK, result);
        } catch (Throwable failure) {
            result.putString("fixture_error", failure.toString());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
