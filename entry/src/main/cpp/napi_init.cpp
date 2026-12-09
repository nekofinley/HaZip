#include "archive_core.h"

#include <exception>
#include <memory>
#include <string>
#include <vector>

#undef LOG_DOMAIN
#define LOG_DOMAIN 0x0001
#undef LOG_TAG
#define LOG_TAG "HaZipNative"

#include "hilog/log.h"
#include "napi/native_api.h"

namespace {

std::string Base64Encode(const std::string& input) {
    static constexpr char kAlphabet[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((input.size() + 2) / 3) * 4);

    size_t idx = 0;
    while (idx + 3 <= input.size()) {
        uint32_t triple = (static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16) |
                          (static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 1])) << 8) |
                          static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 2]));
        out.push_back(kAlphabet[(triple >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(triple >> 12) & 0x3Fu]);
        out.push_back(kAlphabet[(triple >> 6) & 0x3Fu]);
        out.push_back(kAlphabet[triple & 0x3Fu]);
        idx += 3;
    }

    size_t rem = input.size() - idx;
    if (rem == 1) {
        uint32_t val = static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16;
        out.push_back(kAlphabet[(val >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 12) & 0x3Fu]);
        out.push_back('=');
        out.push_back('=');
    } else if (rem == 2) {
        uint32_t val = (static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16) |
                       (static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 1])) << 8);
        out.push_back(kAlphabet[(val >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 12) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 6) & 0x3Fu]);
        out.push_back('=');
    }
    return out;
}

std::string SanitizeUtf8ForJs(const std::string& rawBytes) {
    std::string out;
    out.reserve(rawBytes.size());
    size_t idx = 0;
    const size_t total = rawBytes.size();

    auto appendReplacement = [&out]() {
        out.append("\xEF\xBF\xBD");
    };

    while (idx < total) {
        uint8_t byte0 = static_cast<uint8_t>(rawBytes[idx]);
        if (byte0 < 0x80u) {
            out.push_back(static_cast<char>(byte0));
            ++idx;
        } else if ((byte0 & 0xE0u) == 0xC0u) {
            if (idx + 1 < total) {
                uint8_t byte1 = static_cast<uint8_t>(rawBytes[idx + 1]);
                if ((byte1 & 0xC0u) == 0x80u && byte0 >= 0xC2u) {
                    out.push_back(static_cast<char>(byte0));
                    out.push_back(static_cast<char>(byte1));
                    idx += 2;
                    continue;
                }
            }
            appendReplacement();
            ++idx;
        } else if ((byte0 & 0xF0u) == 0xE0u) {
            if (idx + 2 < total) {
                uint8_t byte1 = static_cast<uint8_t>(rawBytes[idx + 1]);
                uint8_t byte2 = static_cast<uint8_t>(rawBytes[idx + 2]);
                bool validLead = !((byte0 == 0xE0u && byte1 < 0xA0u) || (byte0 == 0xEDu && byte1 >= 0xA0u));
                if (validLead && (byte1 & 0xC0u) == 0x80u && (byte2 & 0xC0u) == 0x80u) {
                    out.push_back(static_cast<char>(byte0));
                    out.push_back(static_cast<char>(byte1));
                    out.push_back(static_cast<char>(byte2));
                    idx += 3;
                    continue;
                }
            }
            appendReplacement();
            ++idx;
        } else if ((byte0 & 0xF8u) == 0xF0u) {
            if (idx + 3 < total) {
                uint8_t byte1 = static_cast<uint8_t>(rawBytes[idx + 1]);
                uint8_t byte2 = static_cast<uint8_t>(rawBytes[idx + 2]);
                uint8_t byte3 = static_cast<uint8_t>(rawBytes[idx + 3]);
                bool validLead = (byte0 <= 0xF4u) &&
                                 !((byte0 == 0xF0u && byte1 < 0x90u) || (byte0 == 0xF4u && byte1 >= 0x90u));
                if (validLead && (byte1 & 0xC0u) == 0x80u &&
                    (byte2 & 0xC0u) == 0x80u && (byte3 & 0xC0u) == 0x80u) {
                    out.push_back(static_cast<char>(byte0));
                    out.push_back(static_cast<char>(byte1));
                    out.push_back(static_cast<char>(byte2));
                    out.push_back(static_cast<char>(byte3));
                    idx += 4;
                    continue;
                }
            }
            appendReplacement();
            ++idx;
        } else {
            appendReplacement();
            ++idx;
        }
    }
    return out;
}

napi_value MakeErrorValue(napi_env env, const std::string& message) {
    napi_value msgVal = nullptr;
    napi_create_string_utf8(env, message.data(), message.size(), &msgVal);
    napi_value errObj = nullptr;
    napi_create_error(env, nullptr, msgVal, &errObj);
    return errObj;
}

napi_value RejectNewPromise(napi_env env, const std::string& message) {
    napi_deferred deferred = nullptr;
    napi_value promise = nullptr;
    if (napi_create_promise(env, &deferred, &promise) != napi_ok) {
        return nullptr;
    }
    napi_reject_deferred(env, deferred, MakeErrorValue(env, message));
    return promise;
}

bool GetStringArg(napi_env env, napi_value val, std::string& outStr) {
    napi_valuetype valType = napi_undefined;
    if (napi_typeof(env, val, &valType) != napi_ok || valType != napi_string) {
        return false;
    }
    size_t strLen = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &strLen) != napi_ok) {
        return false;
    }
    std::string buf(strLen + 1, '\0');
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, val, buf.data(), buf.size(), &copied) != napi_ok) {
        return false;
    }
    buf.resize(copied);
    outStr = std::move(buf);
    return true;
}

bool GetOptionalStringArg(
    napi_env env,
    size_t argc,
    const napi_value* argv,
    size_t argIndex,
    std::string& outStr) {
    outStr.clear();
    if (argIndex >= argc) {
        return true;
    }
    napi_valuetype valType = napi_undefined;
    if (napi_typeof(env, argv[argIndex], &valType) != napi_ok) {
        return false;
    }
    if (valType == napi_undefined || valType == napi_null) {
        return true;
    }
    return GetStringArg(env, argv[argIndex], outStr);
}

bool GetInt32Arg(napi_env env, napi_value val, int32_t& outNum) {
    napi_valuetype valType = napi_undefined;
    if (napi_typeof(env, val, &valType) != napi_ok || valType != napi_number) {
        return false;
    }
    return napi_get_value_int32(env, val, &outNum) == napi_ok;
}

bool GetBoolArg(napi_env env, napi_value val, bool& outBool) {
    napi_valuetype valType = napi_undefined;
    if (napi_typeof(env, val, &valType) != napi_ok || valType != napi_boolean) {
        return false;
    }
    return napi_get_value_bool(env, val, &outBool) == napi_ok;
}

bool GetInt32ArrayArg(napi_env env, napi_value val, std::vector<int32_t>& outVec) {
    bool isArr = false;
    if (napi_is_array(env, val, &isArr) != napi_ok || !isArr) {
        return false;
    }
    uint32_t arrLen = 0;
    if (napi_get_array_length(env, val, &arrLen) != napi_ok) {
        return false;
    }
    outVec.clear();
    outVec.reserve(arrLen);
    for (uint32_t idx = 0; idx < arrLen; ++idx) {
        napi_value elem = nullptr;
        int32_t elemVal = 0;
        if (napi_get_element(env, val, idx, &elem) != napi_ok || !GetInt32Arg(env, elem, elemVal)) {
            return false;
        }
        outVec.push_back(elemVal);
    }
    return true;
}

bool GetStringArrayArg(napi_env env, napi_value val, std::vector<std::string>& outVec) {
    bool isArr = false;
    if (napi_is_array(env, val, &isArr) != napi_ok || !isArr) {
        return false;
    }
    uint32_t arrLen = 0;
    if (napi_get_array_length(env, val, &arrLen) != napi_ok) {
        return false;
    }
    outVec.clear();
    outVec.reserve(arrLen);
    for (uint32_t idx = 0; idx < arrLen; ++idx) {
        napi_value elem = nullptr;
        std::string elemStr;
        if (napi_get_element(env, val, idx, &elem) != napi_ok || !GetStringArg(env, elem, elemStr)) {
            return false;
        }
        outVec.push_back(std::move(elemStr));
    }
    return true;
}

void SetPropString(napi_env env, napi_value obj, const char* key, const std::string& val) {
    napi_value jsVal = nullptr;
    napi_create_string_utf8(env, val.data(), val.size(), &jsVal);
    napi_set_named_property(env, obj, key, jsVal);
}

void SetPropBool(napi_env env, napi_value obj, const char* key, bool val) {
    napi_value jsVal = nullptr;
    napi_get_boolean(env, val, &jsVal);
    napi_set_named_property(env, obj, key, jsVal);
}

void SetPropInt32(napi_env env, napi_value obj, const char* key, int32_t val) {
    napi_value jsVal = nullptr;
    napi_create_int32(env, val, &jsVal);
    napi_set_named_property(env, obj, key, jsVal);
}

void SetPropUInt32(napi_env env, napi_value obj, const char* key, uint32_t val) {
    napi_value jsVal = nullptr;
    napi_create_uint32(env, val, &jsVal);
    napi_set_named_property(env, obj, key, jsVal);
}

void SetPropDouble(napi_env env, napi_value obj, const char* key, double val) {
    napi_value jsVal = nullptr;
    napi_create_double(env, val, &jsVal);
    napi_set_named_property(env, obj, key, jsVal);
}

napi_value CreateOpResultObject(napi_env env, const hazip::ArchiveOpResult& res) {
    napi_value obj = nullptr;
    napi_create_object(env, &obj);
    SetPropBool(env, obj, "ok", res.ok);
    SetPropInt32(env, obj, "processedFiles", res.processedFiles);
    SetPropDouble(env, obj, "totalBytes", static_cast<double>(res.totalBytes));
    SetPropString(env, obj, "errorCode", res.errorCode);
    SetPropString(env, obj, "errorMessage", res.errorMessage);
    return obj;
}

napi_value CreateListResultObject(napi_env env, const hazip::ArchiveListResult& res) {
    napi_value obj = nullptr;
    napi_create_object(env, &obj);
    SetPropBool(env, obj, "ok", res.ok);
    SetPropString(env, obj, "format", res.format);
    SetPropInt32(env, obj, "totalEntries", res.totalEntries);
    SetPropDouble(env, obj, "totalCompressedSize", static_cast<double>(res.totalCompressedSize));
    SetPropDouble(env, obj, "totalUncompressedSize", static_cast<double>(res.totalUncompressedSize));
    SetPropBool(env, obj, "isEncrypted", res.isEncrypted);
    SetPropString(env, obj, "errorCode", res.errorCode);
    SetPropString(env, obj, "errorMessage", res.errorMessage);

    napi_value entriesArr = nullptr;
    napi_create_array_with_length(env, res.entries.size(), &entriesArr);
    for (size_t idx = 0; idx < res.entries.size(); ++idx) {
        const hazip::ArchiveEntryInfo& entry = res.entries[idx];
        napi_value entryObj = nullptr;
        napi_create_object(env, &entryObj);
        SetPropInt32(env, entryObj, "index", entry.index);
        SetPropString(env, entryObj, "rawName", SanitizeUtf8ForJs(entry.rawName));
        SetPropString(env, entryObj, "rawNameBase64", Base64Encode(entry.rawName));
        SetPropBool(env, entryObj, "isUtf8", entry.isUtf8);
        SetPropBool(env, entryObj, "isDirectory", entry.isDirectory);
        SetPropDouble(env, entryObj, "compressedSize", static_cast<double>(entry.compressedSize));
        SetPropDouble(env, entryObj, "uncompressedSize", static_cast<double>(entry.uncompressedSize));
        SetPropDouble(env, entryObj, "modifiedTimeMs", static_cast<double>(entry.modifiedTimeMs));
        SetPropUInt32(env, entryObj, "crc32", entry.crc32);
        SetPropString(env, entryObj, "method", entry.method);
        SetPropBool(env, entryObj, "isEncrypted", entry.isEncrypted);
        napi_set_element(env, entriesArr, static_cast<uint32_t>(idx), entryObj);
    }
    napi_set_named_property(env, obj, "entries", entriesArr);
    return obj;
}

// ============================================================================
// Async Contexts & Workers
// ============================================================================

struct DetectFormatContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string archivePath;
    std::string detectedFormat = "unknown";
    bool hasException = false;
    std::string exceptionMsg;
};

struct ListArchiveContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string archivePath;
    hazip::ArchiveListResult result;
};

struct ExtractAllContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string archivePath;
    std::string destDir;
    std::string password;
    hazip::ArchiveOpResult result;
};

struct ExtractEntryContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string archivePath;
    int32_t entryIndex = 0;
    std::string destFilePath;
    std::string password;
    hazip::ArchiveOpResult result;
};

struct ExtractEntriesContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string archivePath;
    std::vector<int32_t> entryIndices;
    std::string destDir;
    bool preservePaths = true;
    std::string password;
    hazip::ArchiveOpResult result;
};

struct CompressPathsContext {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::vector<std::string> sourcePaths;
    std::string outputArchivePath;
    std::string format;
    int32_t level = 6;
    std::string password;
    hazip::ArchiveOpResult result;
};

template <typename ContextType, typename ExecuteFn, typename ResolveFn>
napi_value LaunchAsyncTask(
    napi_env env,
    const char* resourceNameStr,
    std::unique_ptr<ContextType> ctx,
    ExecuteFn&& execFn,
    ResolveFn&& resolveFn) {
    napi_value promise = nullptr;
    if (napi_create_promise(env, &ctx->deferred, &promise) != napi_ok) {
        return nullptr;
    }

    struct Holder {
        std::unique_ptr<ContextType> ctx;
        ExecuteFn execFn;
        ResolveFn resolveFn;
    };
    auto* holder = new Holder{std::move(ctx), std::forward<ExecuteFn>(execFn), std::forward<ResolveFn>(resolveFn)};

    napi_value resourceName = nullptr;
    napi_create_string_utf8(env, resourceNameStr, NAPI_AUTO_LENGTH, &resourceName);

    napi_status createStatus = napi_create_async_work(
        env,
        nullptr,
        resourceName,
        [](napi_env /*env*/, void* data) {
            auto* taskHolder = static_cast<Holder*>(data);
            taskHolder->execFn(*taskHolder->ctx);
        },
        [](napi_env env, napi_status status, void* data) {
            std::unique_ptr<Holder> taskHolder(static_cast<Holder*>(data));
            if (status == napi_ok) {
                napi_value resVal = taskHolder->resolveFn(env, *taskHolder->ctx);
                napi_resolve_deferred(env, taskHolder->ctx->deferred, resVal);
            } else {
                napi_reject_deferred(
                    env,
                    taskHolder->ctx->deferred,
                    MakeErrorValue(env, "Async archive task cancelled or failed."));
            }
            napi_delete_async_work(env, taskHolder->ctx->work);
        },
        holder,
        &holder->ctx->work);

    if (createStatus != napi_ok) {
        napi_deferred deferred = holder->ctx->deferred;
        delete holder;
        napi_reject_deferred(env, deferred, MakeErrorValue(env, "Failed creating async work."));
        return promise;
    }

    if (napi_queue_async_work(env, holder->ctx->work) != napi_ok) {
        napi_deferred deferred = holder->ctx->deferred;
        napi_delete_async_work(env, holder->ctx->work);
        delete holder;
        napi_reject_deferred(env, deferred, MakeErrorValue(env, "Failed queueing async work."));
        return promise;
    }

    return promise;
}

napi_value NapiDetectFormat(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 1) {
        return RejectNewPromise(env, "detectFormat requires archivePath argument.");
    }
    std::string archivePath;
    if (!GetStringArg(env, argv[0], archivePath)) {
        return RejectNewPromise(env, "detectFormat: archivePath must be a string.");
    }

    auto ctx = std::make_unique<DetectFormatContext>();
    ctx->archivePath = std::move(archivePath);

    return LaunchAsyncTask(
        env,
        "HaZipDetectFormat",
        std::move(ctx),
        [](DetectFormatContext& task) {
            try {
                task.detectedFormat = hazip::DetectArchiveFormat(task.archivePath);
            } catch (const std::exception& ex) {
                task.detectedFormat = "unknown";
                task.hasException = true;
                task.exceptionMsg = ex.what();
                OH_LOG_ERROR(LOG_APP, "detectFormat exception: %{public}s", ex.what());
            } catch (...) {
                task.detectedFormat = "unknown";
                task.hasException = true;
                task.exceptionMsg = "Unknown C++ exception";
            }
        },
        [](napi_env env, const DetectFormatContext& task) -> napi_value {
            napi_value outVal = nullptr;
            napi_create_string_utf8(
                env, task.detectedFormat.data(), task.detectedFormat.size(), &outVal);
            return outVal;
        });
}

napi_value NapiListArchive(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 1) {
        return RejectNewPromise(env, "listArchive requires archivePath argument.");
    }
    std::string archivePath;
    if (!GetStringArg(env, argv[0], archivePath)) {
        return RejectNewPromise(env, "listArchive: archivePath must be a string.");
    }

    auto ctx = std::make_unique<ListArchiveContext>();
    ctx->archivePath = std::move(archivePath);

    return LaunchAsyncTask(
        env,
        "HaZipListArchive",
        std::move(ctx),
        [](ListArchiveContext& task) {
            try {
                task.result = hazip::ListArchive(task.archivePath);
            } catch (const std::exception& ex) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = ex.what();
                OH_LOG_ERROR(LOG_APP, "listArchive exception: %{public}s", ex.what());
            } catch (...) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = "Unknown native exception in listArchive.";
            }
        },
        [](napi_env env, const ListArchiveContext& task) -> napi_value {
            return CreateListResultObject(env, task.result);
        });
}

napi_value NapiExtractAll(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value argv[3]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 2) {
        return RejectNewPromise(env, "extractAll requires archivePath and destDir.");
    }
    std::string archivePath;
    std::string destDir;
    std::string password;
    if (!GetStringArg(env, argv[0], archivePath) ||
        !GetStringArg(env, argv[1], destDir) ||
        !GetOptionalStringArg(env, argc, argv, 2, password)) {
        return RejectNewPromise(env, "extractAll: invalid argument types.");
    }

    auto ctx = std::make_unique<ExtractAllContext>();
    ctx->archivePath = std::move(archivePath);
    ctx->destDir = std::move(destDir);
    ctx->password = std::move(password);

    return LaunchAsyncTask(
        env,
        "HaZipExtractAll",
        std::move(ctx),
        [](ExtractAllContext& task) {
            try {
                task.result = hazip::ExtractAll(task.archivePath, task.destDir, task.password);
            } catch (const std::exception& ex) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = ex.what();
                OH_LOG_ERROR(LOG_APP, "extractAll exception: %{public}s", ex.what());
            } catch (...) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = "Unknown native exception in extractAll.";
            }
        },
        [](napi_env env, const ExtractAllContext& task) -> napi_value {
            return CreateOpResultObject(env, task.result);
        });
}

napi_value NapiExtractEntry(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value argv[4]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 3) {
        return RejectNewPromise(env, "extractEntry requires archivePath, entryIndex, and destFilePath.");
    }
    std::string archivePath;
    int32_t entryIndex = 0;
    std::string destFilePath;
    std::string password;
    if (!GetStringArg(env, argv[0], archivePath) ||
        !GetInt32Arg(env, argv[1], entryIndex) ||
        !GetStringArg(env, argv[2], destFilePath) ||
        !GetOptionalStringArg(env, argc, argv, 3, password)) {
        return RejectNewPromise(env, "extractEntry: invalid argument types.");
    }

    auto ctx = std::make_unique<ExtractEntryContext>();
    ctx->archivePath = std::move(archivePath);
    ctx->entryIndex = entryIndex;
    ctx->destFilePath = std::move(destFilePath);
    ctx->password = std::move(password);

    return LaunchAsyncTask(
        env,
        "HaZipExtractEntry",
        std::move(ctx),
        [](ExtractEntryContext& task) {
            try {
                task.result = hazip::ExtractEntry(
                    task.archivePath, task.entryIndex, task.destFilePath, task.password);
            } catch (const std::exception& ex) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = ex.what();
                OH_LOG_ERROR(LOG_APP, "extractEntry exception: %{public}s", ex.what());
            } catch (...) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = "Unknown native exception in extractEntry.";
            }
        },
        [](napi_env env, const ExtractEntryContext& task) -> napi_value {
            return CreateOpResultObject(env, task.result);
        });
}

napi_value NapiExtractEntries(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value argv[5]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 4) {
        return RejectNewPromise(
            env, "extractEntries requires archivePath, entryIndices, destDir, and preservePaths.");
    }
    std::string archivePath;
    std::vector<int32_t> entryIndices;
    std::string destDir;
    bool preservePaths = true;
    std::string password;
    if (!GetStringArg(env, argv[0], archivePath) ||
        !GetInt32ArrayArg(env, argv[1], entryIndices) ||
        !GetStringArg(env, argv[2], destDir) ||
        !GetBoolArg(env, argv[3], preservePaths) ||
        !GetOptionalStringArg(env, argc, argv, 4, password)) {
        return RejectNewPromise(env, "extractEntries: invalid argument types.");
    }

    auto ctx = std::make_unique<ExtractEntriesContext>();
    ctx->archivePath = std::move(archivePath);
    ctx->entryIndices = std::move(entryIndices);
    ctx->destDir = std::move(destDir);
    ctx->preservePaths = preservePaths;
    ctx->password = std::move(password);

    return LaunchAsyncTask(
        env,
        "HaZipExtractEntries",
        std::move(ctx),
        [](ExtractEntriesContext& task) {
            try {
                task.result = hazip::ExtractEntries(
                    task.archivePath,
                    task.entryIndices,
                    task.destDir,
                    task.preservePaths,
                    task.password);
            } catch (const std::exception& ex) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = ex.what();
                OH_LOG_ERROR(LOG_APP, "extractEntries exception: %{public}s", ex.what());
            } catch (...) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = "Unknown native exception in extractEntries.";
            }
        },
        [](napi_env env, const ExtractEntriesContext& task) -> napi_value {
            return CreateOpResultObject(env, task.result);
        });
}

napi_value NapiCompressPaths(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value argv[5]{};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    if (argc < 4) {
        return RejectNewPromise(
            env, "compressPaths requires sourcePaths, outputArchivePath, format, and level.");
    }
    std::vector<std::string> sourcePaths;
    std::string outputArchivePath;
    std::string format;
    int32_t level = 6;
    std::string password;
    if (!GetStringArrayArg(env, argv[0], sourcePaths) ||
        !GetStringArg(env, argv[1], outputArchivePath) ||
        !GetStringArg(env, argv[2], format) ||
        !GetInt32Arg(env, argv[3], level) ||
        !GetOptionalStringArg(env, argc, argv, 4, password)) {
        return RejectNewPromise(env, "compressPaths: invalid argument types.");
    }

    auto ctx = std::make_unique<CompressPathsContext>();
    ctx->sourcePaths = std::move(sourcePaths);
    ctx->outputArchivePath = std::move(outputArchivePath);
    ctx->format = std::move(format);
    ctx->level = level;
    ctx->password = std::move(password);

    return LaunchAsyncTask(
        env,
        "HaZipCompressPaths",
        std::move(ctx),
        [](CompressPathsContext& task) {
            try {
                task.result = hazip::CompressPaths(
                    task.sourcePaths,
                    task.outputArchivePath,
                    task.format,
                    task.level,
                    task.password);
            } catch (const std::exception& ex) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = ex.what();
                OH_LOG_ERROR(LOG_APP, "compressPaths exception: %{public}s", ex.what());
            } catch (...) {
                task.result.ok = false;
                task.result.errorCode = hazip::ErrorCode::kIoError;
                task.result.errorMessage = "Unknown native exception in compressPaths.";
            }
        },
        [](napi_env env, const CompressPathsContext& task) -> napi_value {
            return CreateOpResultObject(env, task.result);
        });
}

napi_value InitModule(napi_env env, napi_value exports) {
    OH_LOG_INFO(LOG_APP, "Initializing hazip_native module");
    napi_property_descriptor desc[] = {
        {"detectFormat", nullptr, NapiDetectFormat, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"listArchive", nullptr, NapiListArchive, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"extractAll", nullptr, NapiExtractAll, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"extractEntry", nullptr, NapiExtractEntry, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"extractEntries", nullptr, NapiExtractEntries, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"compressPaths", nullptr, NapiCompressPaths, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

napi_module gHazipModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = InitModule,
    .nm_modname = "hazip_native",
    .nm_priv = nullptr,
    .reserved = {nullptr},
};

} // namespace

extern "C" __attribute__((constructor)) void RegisterHazipNativeModule(void) {
    napi_module_register(&gHazipModule);
}
