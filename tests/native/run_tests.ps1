$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$CppDir = Join-Path $RepoRoot "entry\src\main\cpp"
$BuildDir = Join-Path $PSScriptRoot "build"
$IncludeDir = Join-Path $BuildDir "include"

$SdkIncludeDir = "D:\Data\Application\DevEco Studio\sdk\default\openharmony\native\sysroot\usr\include"
$ZlibDllSource = "D:\Data\Application\DevEco Studio\tools\emulator\z.dll"

New-Item -ItemType Directory -Force -Path $IncludeDir | Out-Null
Copy-Item -Force (Join-Path $SdkIncludeDir "zlib.h") (Join-Path $IncludeDir "zlib.h")
Copy-Item -Force (Join-Path $SdkIncludeDir "zconf.h") (Join-Path $IncludeDir "zconf.h")
Copy-Item -Force $ZlibDllSource (Join-Path $BuildDir "z.dll")
$MingwBinDir = Split-Path (Get-Command g++).Source
$MingwPthreadDll = Join-Path $MingwBinDir "libwinpthread-1.dll"
if (Test-Path $MingwPthreadDll) {
    Copy-Item -Force $MingwPthreadDll (Join-Path $BuildDir "libwinpthread-1.dll")
}

$ExePath = Join-Path $BuildDir "test_archive_core.exe"

Write-Host "=== Compiling HaZip native core host tests ==="
& g++ -std=c++17 -O2 -Wall -Wextra -Werror `
    -I $IncludeDir `
    -I $CppDir `
    (Join-Path $CppDir "zip_crypto.cpp") `
    (Join-Path $CppDir "archive_core.cpp") `
    (Join-Path $PSScriptRoot "test_archive_core.cpp") `
    -static-libgcc -static-libstdc++ `
    (Join-Path $BuildDir "z.dll") `
    -o $ExePath

if ($LASTEXITCODE -ne 0) {
    throw "g++ compilation failed with exit code $LASTEXITCODE"
}

Write-Host "=== Running C++ unit tests ==="
& $ExePath
if ($LASTEXITCODE -ne 0) {
    throw "C++ unit tests failed with exit code $LASTEXITCODE"
}

Write-Host "=== Running Python bidirectional interop & security tests ==="
$OutputEncoding = [System.Text.Encoding]::UTF8
$InteropScript = @'
import base64
import gzip
import io
import json
import os
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile
import zlib

EXE = sys.argv[1]

def run_cli(*args):
    proc = subprocess.run([EXE, *args], capture_output=True, text=True, encoding="utf-8", check=True)
    return proc.stdout.strip()

def run_json(*args):
    return json.loads(run_cli(*args))

def make_zipcrypto_entry_bytes(name_bytes: bytes, plain: bytes, pwd: bytes, use_data_desc: bool = False) -> bytes:
    # Build minimal valid ZipCrypto ZIP using zlib raw deflate or store
    crc = zlib.crc32(plain) & 0xFFFFFFFF
    comp_obj = zlib.compressobj(6, zlib.DEFLATED, -zlib.MAX_WBITS)
    comp_data = comp_obj.compress(plain) + comp_obj.flush()

    # PKWARE ZipCrypto implementation in Python to craft bit-3 encrypted test ZIP
    crc_table = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = (c >> 1) ^ 0xEDB88320 if (c & 1) else (c >> 1)
        crc_table.append(c)

    keys = [0x12345678, 0x23456789, 0x34567890]
    def update_keys(b: int):
        keys[0] = ((keys[0] >> 8) ^ crc_table[(keys[0] ^ b) & 0xFF]) & 0xFFFFFFFF
        keys[1] = ((keys[1] + (keys[0] & 0xFF)) * 134775813 + 1) & 0xFFFFFFFF
        keys[2] = ((keys[2] >> 8) ^ crc_table[(keys[2] ^ (keys[1] >> 24)) & 0xFF]) & 0xFFFFFFFF

    def decrypt_byte() -> int:
        t = (keys[2] & 0xFFFF) | 2
        return ((t * (t ^ 1)) >> 8) & 0xFF

    def enc_byte(b: int) -> int:
        k = decrypt_byte()
        update_keys(b)
        return b ^ k

    for b in pwd:
        update_keys(b)

    dos_time = 0x5A34
    dos_date = 0x5989
    check_byte = ((dos_time >> 8) & 0xFF) if use_data_desc else ((crc >> 24) & 0xFF)
    header_plain = bytes([11, 22, 33, 44, 55, 66, 77, 88, 99, 101, 111, check_byte])
    enc_payload = bytes(enc_byte(b) for b in header_plain + comp_data)
    comp_size = len(enc_payload)
    uncomp_size = len(plain)
    flags = 0x0801 | (0x0008 if use_data_desc else 0)

    local_hdr = struct.pack(
        "<IHHHHHIIIHH",
        0x04034B50, 20, flags, 8, dos_time, dos_date,
        0 if use_data_desc else crc,
        0 if use_data_desc else comp_size,
        0 if use_data_desc else uncomp_size,
        len(name_bytes), 0
    )
    dd = struct.pack("<IIII", 0x08074B50, crc, comp_size, uncomp_size) if use_data_desc else b""
    cd_offset = len(local_hdr) + len(name_bytes) + len(enc_payload) + len(dd)
    cd_hdr = struct.pack(
        "<IHHHHHHIIIHHHHHII",
        0x02014B50, 0x0314, 20, flags, 8, dos_time, dos_date,
        crc, comp_size, uncomp_size, len(name_bytes), 0, 0, 0, 0, 0x20, 0
    )
    eocd = struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, 1, 1, len(cd_hdr) + len(name_bytes), cd_offset, 0)
    return local_hdr + name_bytes + enc_payload + dd + cd_hdr + name_bytes + eocd

with tempfile.TemporaryDirectory(prefix="hazip_py_interop_") as tmp:
    # 1. C++ -> Python (ZIP Store, Deflate, ZipCrypto, TAR LongName, TAR.GZ, GZ)
    src_dir = os.path.join(tmp, "src_data")
    os.makedirs(os.path.join(src_dir, "sub"), exist_ok=True)
    sample_text = "Interop Hello \u4f60\u597d\u4e16\u754c!\n" * 20
    sample_bin = bytes((i * 37) & 0xFF for i in range(90000))
    with open(os.path.join(src_dir, "readme.txt"), "wb") as f:
        f.write(sample_text.encode("utf-8"))
    with open(os.path.join(src_dir, "sub", "data.bin"), "wb") as f:
        f.write(sample_bin)

    cpp_zip_def = os.path.join(tmp, "cpp_def.zip")
    res = run_json("--compress", "zip", "6", cpp_zip_def, "", src_dir)
    assert res["ok"], res
    with zipfile.ZipFile(cpp_zip_def, "r") as zf:
        assert zf.testzip() is None
        assert zf.read("src_data/readme.txt").decode("utf-8") == sample_text
        assert zf.read("src_data/sub/data.bin") == sample_bin

    cpp_zip_enc = os.path.join(tmp, "cpp_enc.zip")
    res = run_json("--compress", "zip", "6", cpp_zip_enc, "PyPass!99", src_dir)
    assert res["ok"], res
    with zipfile.ZipFile(cpp_zip_enc, "r") as zf:
        zf.setpassword(b"PyPass!99")
        assert zf.read("src_data/readme.txt").decode("utf-8") == sample_text
        assert zf.read("src_data/sub/data.bin") == sample_bin

    cpp_tgz = os.path.join(tmp, "cpp_out.tar.gz")
    res = run_json("--compress", "tar.gz", "6", cpp_tgz, "", src_dir)
    assert res["ok"], res
    with tarfile.open(cpp_tgz, "r:gz") as tf:
        assert tf.extractfile("src_data/readme.txt").read().decode("utf-8") == sample_text
        assert tf.extractfile("src_data/sub/data.bin").read() == sample_bin

    cpp_gz = os.path.join(tmp, "cpp_single.bin.gz")
    res = run_json("--compress", "gz", "6", cpp_gz, "", os.path.join(src_dir, "sub", "data.bin"))
    assert res["ok"], res
    with gzip.open(cpp_gz, "rb") as gf:
        assert gf.read() == sample_bin

    # 2. Python -> C++ (ZIP + GBK rawNameBase64 + Bit3 encrypted, TAR PAX/LongName, multi-member GZ)
    py_zip = os.path.join(tmp, "py_gbk.zip")
    gbk_name = "\u4e2d\u6587legacy.txt".encode("gbk")
    placeholder_name = "X" * len(gbk_name)
    with zipfile.ZipFile(py_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("normal/utf8_\u4f60\u597d.txt", "UTF8 OK".encode("utf-8"))
        # Craft raw GBK entry without UTF-8 flag (flag_bits=0)
        zi = zipfile.ZipInfo(filename=placeholder_name)
        zi.flag_bits = 0
        zf.writestr(zi, "GBK OK".encode("utf-8"))
    # Patch placeholder filename bytes in-place to exact GBK bytes
    with open(py_zip, "rb") as f:
        raw_zip = f.read()
    patched_zip = raw_zip.replace(placeholder_name.encode("ascii"), gbk_name)
    with open(py_zip, "wb") as f:
        f.write(patched_zip)

    list_gbk = run_json("--list", py_zip)
    assert list_gbk["ok"] and list_gbk["totalEntries"] == 2, list_gbk
    assert list_gbk["entries"][1]["isUtf8"] is False
    assert base64.b64decode(list_gbk["entries"][1]["rawNameBase64"]) == gbk_name

    # Bit-3 Data Descriptor encrypted ZIP from Python
    bit3_zip = os.path.join(tmp, "bit3_enc.zip")
    with open(bit3_zip, "wb") as f:
        f.write(make_zipcrypto_entry_bytes(b"secret.txt", b"Bit3 Encrypted Content!", b"Bit3Pwd", use_data_desc=True))
    bit3_out = os.path.join(tmp, "bit3_out")
    bad_bit3 = run_json("--extract-all", bit3_zip, bit3_out, "WrongBit3")
    assert not bad_bit3["ok"] and bad_bit3["errorCode"] == "WRONG_PASSWORD", bad_bit3
    ok_bit3 = run_json("--extract-all", bit3_zip, bit3_out, "Bit3Pwd")
    assert ok_bit3["ok"], ok_bit3
    with open(os.path.join(bit3_out, "secret.txt"), "rb") as f:
        assert f.read() == b"Bit3 Encrypted Content!"

    # PAX TAR.GZ from Python
    py_pax_tgz = os.path.join(tmp, "py_pax.tar.gz")
    long_pax_name = "pax_root/" + ("segment_xyz_" * 12) + "leaf_\u6587\u4ef6.txt"
    with tarfile.open(py_pax_tgz, "w:gz", format=tarfile.PAX_FORMAT) as tf:
        payload = b"PAX long unicode content"
        ti = tarfile.TarInfo(name=long_pax_name)
        ti.size = len(payload)
        tf.addfile(ti, io.BytesIO(payload))
    pax_out = os.path.join(tmp, "pax_out")
    res = run_json("--extract-all", py_pax_tgz, pax_out)
    assert res["ok"], res
    with open(os.path.join(pax_out, *long_pax_name.split("/")), "rb") as f:
        assert f.read() == b"PAX long unicode content"

    # Multi-member GZ from Python
    multi_gz = os.path.join(tmp, "multi.txt.gz")
    with open(multi_gz, "wb") as f:
        f.write(gzip.compress(b"Part One + "))
        f.write(gzip.compress(b"Part Two!"))
    multi_out = os.path.join(tmp, "multi_out")
    res = run_json("--extract-all", multi_gz, multi_out)
    assert res["ok"], res
    with open(os.path.join(multi_out, "multi.txt"), "rb") as f:
        assert f.read() == b"Part One + Part Two!"

    # 3. Security Tests: Zip-Slip, Tar-Slip, GZ-Slip MUST be blocked with PATH_TRAVERSAL
    outside_marker = os.path.join(tmp, "evil_outside.txt")
    for idx, bad_zip_name in enumerate(["../../evil_outside.txt", "/evil_abs.txt", "C:\\evil_drive.txt"]):
        slip_zip = os.path.join(tmp, f"slip_{idx}.zip")
        with zipfile.ZipFile(slip_zip, "w") as zf:
            zf.writestr(bad_zip_name, "pwned")
        slip_out = os.path.join(tmp, f"slip_zip_out_{idx}")
        res = run_json("--extract-all", slip_zip, slip_out)
        assert not res["ok"] and res["errorCode"] == "PATH_TRAVERSAL", res
        assert not os.path.exists(outside_marker)

    slip_tar = os.path.join(tmp, "slip.tar.gz")
    with tarfile.open(slip_tar, "w:gz") as tf:
        ti = tarfile.TarInfo(name="../evil_outside.txt")
        ti.size = 5
        tf.addfile(ti, io.BytesIO(b"pwned"))
    res = run_json("--extract-all", slip_tar, os.path.join(tmp, "slip_tar_out"))
    assert not res["ok"] and res["errorCode"] == "PATH_TRAVERSAL", res
    assert not os.path.exists(outside_marker)

    slip_gz = os.path.join(tmp, "slip.gz")
    # Construct raw RFC1952 gzip with malicious FNAME = "../../evil_outside.txt"
    comp_obj = zlib.compressobj(6, zlib.DEFLATED, -zlib.MAX_WBITS)
    raw_deflate = comp_obj.compress(b"pwned") + comp_obj.flush()
    raw_gz = (
        b"\x1f\x8b\x08\x08\x00\x00\x00\x00\x00\xff"
        + b"../../evil_outside.txt\x00"
        + raw_deflate
        + struct.pack("<II", zlib.crc32(b"pwned") & 0xFFFFFFFF, 5)
    )
    with open(slip_gz, "wb") as f:
        f.write(raw_gz)
    res = run_json("--extract-all", slip_gz, os.path.join(tmp, "slip_gz_out"))
    assert not res["ok"] and res["errorCode"] == "PATH_TRAVERSAL", res
    assert not os.path.exists(outside_marker)

print("All Python bidirectional interop & security tests PASSED!")
'@

$InteropScript | python - $ExePath
if ($LASTEXITCODE -ne 0) {
    throw "Python interop tests failed with exit code $LASTEXITCODE"
}

Write-Host "=== ALL NATIVE TESTS PASSED ==="
exit 0
