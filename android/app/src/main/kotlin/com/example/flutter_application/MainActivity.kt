package com.example.flutter_application

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private val updateChannel = "com.sudatel.app/update"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updateChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "validateApk" -> {
                        val path = call.argument<String>("path")
                        val expectedVersionCode = call.argument<Number>("versionCode")?.toLong()
                        if (path == null || expectedVersionCode == null) {
                            result.error("INVALID_ARGUMENT", "Missing APK validation data", null)
                        } else {
                            result.success(validateApk(path, expectedVersionCode))
                        }
                    }
                    "canRequestInstallPackages" -> {
                        result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                                packageManager.canRequestPackageInstalls()
                        )
                    }
                    "openInstallPermissionSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun validateApk(path: String, expectedVersionCode: Long): Map<String, Any> {
        val apkFile = File(path)
        if (!apkFile.isFile) return mapOf("valid" to false, "reason" to "file_missing")

        val archiveInfo = packageManager.getPackageArchiveInfo(
            path,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                @Suppress("DEPRECATION")
                PackageManager.GET_SIGNATURES
            }
        ) ?: return mapOf("valid" to false, "reason" to "invalid_apk")

        if (archiveInfo.packageName != packageName) {
            return mapOf("valid" to false, "reason" to "application_id_mismatch")
        }

        val installedInfo = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(
                        PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                    )
                )
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P ->
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
            else -> {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
            }
        }
        val archiveCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            archiveInfo.versionCode.toLong()
        }
        val installedCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            installedInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            installedInfo.versionCode.toLong()
        }
        if (archiveCode != expectedVersionCode || archiveCode <= installedCode) {
            return mapOf("valid" to false, "reason" to "version_code_mismatch")
        }
        val installedSignatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            installedInfo.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            installedInfo.signatures
        }
        val archiveSignatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            archiveInfo.signatures
        }
        val installedDigests = installedSignatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray()).toList()
        }.toSet()
        val archiveDigests = archiveSignatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray()).toList()
        }.toSet()
        if (installedDigests.intersect(archiveDigests).isEmpty()) {
            return mapOf("valid" to false, "reason" to "signature_mismatch")
        }

        return mapOf("valid" to true)
    }
}
