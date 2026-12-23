package com.theresiansquest.updater;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

import java.io.File;
import java.io.FileInputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.util.Locale;

public final class GodotAndroidUpdater extends GodotPlugin {
    public static final String PLUGIN_NAME = "TheresianAndroidUpdateBridge";
    public static final String PACKAGE_ID = "com.theresiansquest.game";
    public static final String SIGNER_SHA256 = "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5";
    static final String ACTION_INSTALL_STATUS = "com.theresiansquest.game.ANDROID_UPDATE_INSTALL_STATUS";
    static final String PREFS = "android_update_bridge";
    static final String PREF_STATUS = "install_status";
    private static volatile GodotAndroidUpdater activeInstance;

    public GodotAndroidUpdater(Godot godot) {
        super(godot);
        activeInstance = this;
    }

    @Override
    public String getPluginName() {
        return PLUGIN_NAME;
    }

    static void recordInstallStatus(String status) {
        GodotAndroidUpdater instance = activeInstance;
        if (instance != null && instance.getActivity() != null) {
            instance.getActivity().getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
                    .edit().putString(PREF_STATUS, status).apply();
        }
    }

    @UsedByGodot
    public String getInstalledPackageName() {
        Activity activity = getActivity();
        return activity == null ? "" : activity.getPackageName();
    }

    @UsedByGodot
    public long getInstalledVersionCode() {
        Activity activity = getActivity();
        if (activity == null) return -1L;
        try {
            PackageInfo info = getPackageInfo(activity.getPackageManager(), activity.getPackageName());
            return Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
        } catch (PackageManager.NameNotFoundException exception) {
            return -1L;
        }
    }

    @UsedByGodot
    public String getInstalledSignerSha256() {
        Activity activity = getActivity();
        if (activity == null) return "";
        try {
            PackageInfo info = getPackageInfo(activity.getPackageManager(), activity.getPackageName());
            Signature[] signatures = Build.VERSION.SDK_INT >= 28 && info.signingInfo != null
                    ? info.signingInfo.getApkContentsSigners() : info.signatures;
            return firstSignatureFingerprint(signatures);
        } catch (PackageManager.NameNotFoundException exception) {
            return "";
        }
    }

    @UsedByGodot
    public String getUpdateDirectoryPath() {
        Activity activity = getActivity();
        return activity == null ? "" : new File(activity.getFilesDir(), "updates").getAbsolutePath();
    }

    @UsedByGodot
    public boolean canInstallPackages() {
        Activity activity = getActivity();
        return activity != null && (Build.VERSION.SDK_INT < 26 || activity.getPackageManager().canRequestPackageInstalls());
    }

    @UsedByGodot
    public boolean openInstallPermissionSettings() {
        Activity activity = getActivity();
        if (activity == null || Build.VERSION.SDK_INT < 26) return false;
        try {
            Intent intent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + activity.getPackageName()));
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
            return true;
        } catch (RuntimeException exception) {
            return false;
        }
    }

    @UsedByGodot
    public String verifyApkMetadata(String apkPath, String expectedPackage, long expectedVersionCode, String expectedSignerSha256) {
        return verifyApk(apkPath, expectedPackage, expectedVersionCode, expectedSignerSha256);
    }

    @UsedByGodot
    public String installVerifiedApk(String apkPath, String expectedPackage, long expectedVersionCode, String expectedSignerSha256) {
        String validation = verifyApk(apkPath, expectedPackage, expectedVersionCode, expectedSignerSha256);
        if (!"OK".equals(validation)) return validation;
        if (!canInstallPackages()) return "INSTALL_PERMISSION_REQUIRED";
        Activity activity = getActivity();
        if (activity == null) return "INSTALLER_UNAVAILABLE";

        recordInstallStatus("PREPARING");
        File apk = new File(apkPath);
        new Thread(() -> createInstallSession(activity, apk), "quest-apk-installer").start();
        return "INSTALL_PREPARING";
    }

    @UsedByGodot
    public String getInstallOperationStatus() {
        Activity activity = getActivity();
        if (activity == null) return "UNAVAILABLE";
        return activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
                .getString(PREF_STATUS, "IDLE");
    }

    private String verifyApk(String apkPath, String expectedPackage, long expectedVersionCode, String expectedSignerSha256) {
        Activity activity = getActivity();
        if (activity == null) return "BRIDGE_UNAVAILABLE";
        if (!PACKAGE_ID.equals(expectedPackage) || !PACKAGE_ID.equals(activity.getPackageName())) return "PACKAGE_MISMATCH";
        String expectedSigner = normalizeFingerprint(expectedSignerSha256);
        if (!SIGNER_SHA256.equals(expectedSigner)) return "SIGNER_PIN_MISMATCH";

        try {
            File updatesDirectory = new File(activity.getFilesDir(), "updates").getCanonicalFile();
            File apk = new File(apkPath).getCanonicalFile();
            String allowedPrefix = updatesDirectory.getPath() + File.separator;
            if (!apk.getPath().startsWith(allowedPrefix) || !apk.isFile() || !apk.getName().equals("quest-update.apk")) {
                return "APK_PATH_REJECTED";
            }

            int signingFlag = Build.VERSION.SDK_INT >= 28
                    ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
            PackageInfo info = activity.getPackageManager().getPackageArchiveInfo(apk.getAbsolutePath(), signingFlag);
            if (info == null) return "APK_METADATA_INVALID";
            if (!PACKAGE_ID.equals(info.packageName)) return "APK_PACKAGE_MISMATCH";
            long actualVersion = Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
            if (actualVersion != expectedVersionCode || actualVersion <= getInstalledVersionCode()) return "APK_VERSION_MISMATCH";
            Signature[] signatures = Build.VERSION.SDK_INT >= 28 && info.signingInfo != null
                    ? info.signingInfo.getApkContentsSigners() : info.signatures;
            String actualSigner = firstSignatureFingerprint(signatures);
            if (!SIGNER_SHA256.equals(actualSigner) || !expectedSigner.equals(actualSigner)) return "APK_SIGNER_MISMATCH";
            return "OK";
        } catch (Exception exception) {
            return "APK_METADATA_INVALID";
        }
    }

    private void createInstallSession(Activity activity, File apk) {
        int sessionId = -1;
        try {
            PackageInstaller installer = activity.getPackageManager().getPackageInstaller();
            PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
            params.setAppPackageName(PACKAGE_ID);
            params.setSize(apk.length());
            if (Build.VERSION.SDK_INT >= 31) {
                params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED);
            }
            sessionId = installer.createSession(params);

            try (PackageInstaller.Session session = installer.openSession(sessionId);
                 FileInputStream input = new FileInputStream(apk);
                 OutputStream output = session.openWrite("base.apk", 0, apk.length())) {
                byte[] buffer = new byte[64 * 1024];
                int count;
                while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
                session.fsync(output);
                Intent statusIntent = new Intent(activity, InstallStatusReceiver.class).setAction(ACTION_INSTALL_STATUS);
                int flags = PendingIntent.FLAG_UPDATE_CURRENT;
                if (Build.VERSION.SDK_INT >= 31) flags |= PendingIntent.FLAG_MUTABLE;
                PendingIntent callback = PendingIntent.getBroadcast(activity, sessionId, statusIntent, flags);
                recordInstallStatus("AWAITING_SYSTEM_CONFIRMATION");
                session.commit(callback.getIntentSender());
            }
        } catch (Exception exception) {
            if (sessionId >= 0) {
                try { activity.getPackageManager().getPackageInstaller().abandonSession(sessionId); }
                catch (RuntimeException ignored) { }
            }
            recordInstallStatus("INSTALLER_FAILED");
        }
    }

    private static PackageInfo getPackageInfo(PackageManager packageManager, String packageName) throws PackageManager.NameNotFoundException {
        if (Build.VERSION.SDK_INT >= 33) {
            return packageManager.getPackageInfo(packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES));
        }
        int signingFlag = Build.VERSION.SDK_INT >= 28
                ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
        return packageManager.getPackageInfo(packageName, signingFlag);
    }

    private static String firstSignatureFingerprint(Signature[] signatures) {
        if (signatures == null || signatures.length == 0) return "";
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(signatures[0].toByteArray());
            StringBuilder value = new StringBuilder(digest.length * 2);
            for (byte item : digest) value.append(String.format(Locale.ROOT, "%02X", item));
            return value.toString();
        } catch (Exception exception) {
            return "";
        }
    }

    private static String normalizeFingerprint(String value) {
        return value == null ? "" : value.replace(":", "").replace(" ", "").toUpperCase(Locale.ROOT);
    }
}
