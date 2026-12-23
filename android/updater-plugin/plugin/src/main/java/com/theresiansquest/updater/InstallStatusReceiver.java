package com.theresiansquest.updater;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.os.Build;

public final class InstallStatusReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !GodotAndroidUpdater.ACTION_INSTALL_STATUS.equals(intent.getAction())) return;
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            GodotAndroidUpdater.recordInstallStatus("PENDING_USER_ACTION");
            Intent confirmation = readConfirmationIntent(intent);
            if (confirmation != null) {
                confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                try { context.startActivity(confirmation); }
                catch (RuntimeException exception) { GodotAndroidUpdater.recordInstallStatus("CONFIRMATION_UNAVAILABLE"); }
            } else {
                GodotAndroidUpdater.recordInstallStatus("CONFIRMATION_UNAVAILABLE");
            }
            return;
        }
        if (status == PackageInstaller.STATUS_SUCCESS) {
            GodotAndroidUpdater.recordInstallStatus("INSTALLED");
        } else {
            GodotAndroidUpdater.recordInstallStatus("INSTALLER_FAILED");
        }
    }

    private Intent readConfirmationIntent(Intent source) {
        if (Build.VERSION.SDK_INT >= 33) return source.getParcelableExtra(Intent.EXTRA_INTENT, Intent.class);
        return source.getParcelableExtra(Intent.EXTRA_INTENT);
    }
}
