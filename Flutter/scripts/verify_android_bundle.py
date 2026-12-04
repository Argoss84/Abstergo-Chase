"""Check release metadata and ELF LOAD alignment in the built Android bundle."""

import argparse
import json
from pathlib import Path
import struct
import xml.etree.ElementTree as ET
from zipfile import ZipFile


def verify(bundle, manifest):
    namespace = "{http://schemas.android.com/apk/res/android}"
    root = ET.parse(manifest).getroot()
    sdk = root.find("uses-sdk")
    app = root.find("application")
    app_id = next((item.get(namespace + "value") for item in app.findall("meta-data")
                   if item.get(namespace + "name") == "com.google.android.gms.ads.APPLICATION_ID"), None)
    libraries = []
    failures = []
    with ZipFile(bundle) as archive:
        # These messages belong to GeneratedPluginRegistrant's native add()
        # calls. Stale registration can build successfully but fail at runtime.
        dex_files = [archive.read(name) for name in archive.namelist()
                     if name.startswith('base/dex/') and name.endswith('.dex')]
        required_plugins = ('flutter_secure_storage', 'google_mobile_ads', 'url_launcher_android')
        missing_plugins = [plugin for plugin in required_plugins
                           if not any(f'Error registering plugin {plugin},'.encode() in dex
                                      for dex in dex_files)]
        assert not missing_plugins, f'Missing native plugin registration in AAB: {missing_plugins}'
        for name in archive.namelist():
            if not name.endswith(".so") or not any(abi in name for abi in ("arm64-v8a/", "x86_64/")):
                continue
            data = archive.read(name)
            if data[:5] != b"\x7fELF\x02" or data[5] != 1:
                failures.append({"file": name, "error": "Unexpected ELF format"})
                continue
            offset = struct.unpack_from("<Q", data, 32)[0]
            entry_size, entry_count = struct.unpack_from("<HH", data, 54)
            alignments = []
            for index in range(entry_count):
                entry = struct.unpack_from("<IIQQQQQQ", data, offset + entry_size * index)
                if entry[0] == 1:  # PT_LOAD
                    alignments.append(entry[7])
            libraries.append({"file": name, "minimum_load_alignment": min(alignments)})
            if not alignments or min(alignments) < 16384:
                failures.append({"file": name, "error": "LOAD alignment is smaller than 16 KiB"})
        signed = any(name.startswith("META-INF/") and name.endswith((".RSA", ".EC", ".DSA"))
                     for name in archive.namelist())
    assert root.get("package") == "com.brokenveilprotocol.app"
    assert int(sdk.get(namespace + "targetSdkVersion")) >= 36
    assert signed, "No JAR signature in the AAB; verify it with jarsigner too."
    assert app_id, "AdMob application ID missing from the merged manifest."
    result = {
        "bundle": str(Path(bundle).resolve()),
        "version_name": root.get(namespace + "versionName"),
        "version_code": root.get(namespace + "versionCode"),
        "target_sdk": sdk.get(namespace + "targetSdkVersion"),
        "admob_app_id": app_id,
        "signature_present": signed,
        "android_plugin_registrations_verified": list(required_plugins),
        "native_64bit_libraries_checked": len(libraries),
        "native_16k_alignment_failures": failures,
    }
    print(json.dumps(result, indent=2))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", default="build/app/outputs/bundle/release/app-release.aab")
    parser.add_argument("--manifest", default="build/app/intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml")
    verify(**vars(parser.parse_args()))
