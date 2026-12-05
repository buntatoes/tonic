// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows COM ABI foundations, 16-byte GUIDs, atomic reference counting,
// SAPI 5 data structures, and comptime-verified COM vtable layouts (-betterC).

module tonic.com.abi;

import core.atomic : atomicOp, atomicLoad;

alias DllBool = int;
enum DllBool DLL_TRUE = 1;
enum DllBool DLL_FALSE = 0;

struct HResult {
    enum int S_OK = 0;
    enum int S_FALSE = 1;
    enum int E_NOTIMPL = cast(int) 0x8000_4001;
    enum int E_NOINTERFACE = cast(int) 0x8000_4002;
    enum int E_POINTER = cast(int) 0x8000_4003;
    enum int E_ABORT = cast(int) 0x8000_4004;
    enum int E_FAIL = cast(int) 0x8000_4005;
    enum int E_UNEXPECTED = cast(int) 0x8000_FFFF;
    enum int E_ACCESSDENIED = cast(int) 0x8007_0005;
    enum int E_HANDLE = cast(int) 0x8007_0006;
    enum int E_OUTOFMEMORY = cast(int) 0x8007_000E;
    enum int E_INVALIDARG = cast(int) 0x8007_0057;
    enum int CLASS_E_NOAGGREGATION = cast(int) 0x8004_0110;
    enum int CLASS_E_CLASSNOTAVAILABLE = cast(int) 0x8004_0111;

    enum int SPERR_UNINITIALIZED = cast(int) 0x8004_5001;
    enum int SPERR_ALREADY_INITIALIZED = cast(int) 0x8004_5002;
    enum int SPERR_UNSUPPORTED_FORMAT = cast(int) 0x8004_5003;
    enum int SPERR_INVALID_FLAGS = cast(int) 0x8004_5004;
    enum int SPERR_NO_MORE_ITEMS = cast(int) 0x8004_5039;
    enum int SPERR_NOT_FOUND = cast(int) 0x8004_503A;

    static bool succeeded(int hr) @nogc nothrow pure @safe { return hr >= 0; }
    static bool failed(int hr) @nogc nothrow pure @safe { return hr < 0; }
}

struct Guid {
    uint data1;
    ushort data2;
    ushort data3;
    ubyte[8] data4;

    bool eql(const ref Guid other) const @nogc nothrow pure @safe {
        return data1 == other.data1 &&
               data2 == other.data2 &&
               data3 == other.data3 &&
               data4 == other.data4;
    }

    static Guid from(uint d1, ushort d2, ushort d3,
                     ubyte b0, ubyte b1, ubyte b2, ubyte b3,
                     ubyte b4, ubyte b5, ubyte b6, ubyte b7) @nogc nothrow pure @safe {
        Guid g;
        g.data1 = d1;
        g.data2 = d2;
        g.data3 = d3;
        g.data4 = [b0, b1, b2, b3, b4, b5, b6, b7];
        return g;
    }
}

static assert(Guid.sizeof == 16);

struct CLSID {
    static immutable Guid SpVoice = Guid.from(0x96749377, 0x3391, 0x11D2, 0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96);
    static immutable Guid SpInprocRecognizer = Guid.from(0x41B89B6B, 0x9399, 0x11D2, 0x96, 0x23, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    static immutable Guid SpSharedRecognizer = Guid.from(0x3BEE4890, 0x4FE9, 0x4A37, 0x8C, 0x1E, 0x5E, 0x7E, 0x12, 0x79, 0x1C, 0x1F);
    static immutable Guid SpObjectTokenCategory = Guid.from(0xA910187F, 0x0C7A, 0x45AC, 0x92, 0xCC, 0x59, 0xED, 0xAF, 0xB7, 0x7B, 0x53);
    static immutable Guid SpObjectToken = Guid.from(0xEF411752, 0x3736, 0x4CB4, 0x9C, 0x8C, 0x8E, 0xF4, 0xCC, 0xB5, 0x8E, 0xFE);
    static immutable Guid SpStream = Guid.from(0x715D9C59, 0x4442, 0x11D2, 0x96, 0x05, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
}

struct IID {
    static immutable Guid IUnknown = Guid.from(0x00000000, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);
    static immutable Guid IClassFactory = Guid.from(0x00000001, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);
    static immutable Guid ISequentialStream = Guid.from(0x0C733A30, 0x2A1C, 0x11CE, 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D);
    static immutable Guid IStream = Guid.from(0x0000000C, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);

    static immutable Guid ISpNotifySink = Guid.from(0x259684DC, 0x37C3, 0x11D2, 0x96, 0x03, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    static immutable Guid ISpNotifySource = Guid.from(0x5EFF4AEF, 0x8487, 0x11D2, 0x96, 0x1C, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    static immutable Guid ISpEventSource = Guid.from(0xBE7A9CCE, 0x5F9E, 0x11D2, 0x96, 0x0F, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);

    static immutable Guid ISpVoice = Guid.from(0x6C44DF74, 0x72B9, 0x4992, 0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4);
    static immutable Guid ISpPhrase = Guid.from(0x1A5C0354, 0xB621, 0x4B5A, 0x87, 0x91, 0xD3, 0x06, 0xED, 0x37, 0x9E, 0x53);
    static immutable Guid ISpRecoResult = Guid.from(0x20B053BE, 0xE235, 0x43CD, 0x9A, 0x2A, 0x8D, 0x17, 0xA4, 0x8B, 0x78, 0x42);
    static immutable Guid ISpProperties = Guid.from(0x5B4FB971, 0xB115, 0x4DE1, 0xAD, 0x97, 0xE4, 0x82, 0xE3, 0xBF, 0x6E, 0xE4);
    static immutable Guid ISpRecognizer = Guid.from(0xC2B5F241, 0xDAA0, 0x4507, 0x9E, 0x16, 0x5A, 0x1E, 0xAA, 0x2B, 0x7A, 0x5C);
    static immutable Guid ISpRecoContext = Guid.from(0xF740A62F, 0x7C15, 0x489E, 0x82, 0x34, 0x94, 0x0A, 0x33, 0xD9, 0x27, 0x2D);
    static immutable Guid ISpGrammarBuilder = Guid.from(0x8137828F, 0x591A, 0x4A42, 0xBE, 0x58, 0x49, 0xEA, 0x7E, 0xBA, 0xAC, 0x68);
    static immutable Guid ISpRecoGrammar = Guid.from(0x2177DB29, 0x7F45, 0x47D0, 0x85, 0x54, 0x06, 0x7E, 0x91, 0xC8, 0x05, 0x02);

    static immutable Guid ISpDataKey = Guid.from(0x14056581, 0xE16C, 0x11D2, 0xBB, 0x90, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0xC0);
    static immutable Guid ISpObjectTokenCategory = Guid.from(0x2D3D3845, 0x39AF, 0x4850, 0xBB, 0xF9, 0x40, 0xB4, 0x97, 0x80, 0x01, 0x1D);
    static immutable Guid ISpObjectToken = Guid.from(0x14056589, 0xE16C, 0x11D2, 0xBB, 0x90, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0xC0);
    static immutable Guid IEnumSpObjectTokens = Guid.from(0x06B64F9E, 0x7FDA, 0x11D2, 0xB4, 0xF2, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96);
    static immutable Guid ISpStreamFormat = Guid.from(0xBED530BE, 0x2606, 0x4F4D, 0xA1, 0xC0, 0x54, 0xC5, 0xCD, 0xA5, 0x56, 0x6F);
    static immutable Guid ISpStream = Guid.from(0x12E3CCA9, 0x7518, 0x44C5, 0xA5, 0xE7, 0xBA, 0x5A, 0x79, 0xCB, 0x92, 0x9E);
}

struct ComRefCount {
    shared uint count = 1;

    uint addRef() @nogc nothrow { return atomicOp!"+="(count, 1); }
    uint release() @nogc nothrow { return atomicOp!"-="(count, 1); }
    uint load() const @nogc nothrow { return atomicLoad(count); }
}

struct SpeakFlags {
    enum uint SPF_DEFAULT = 0;
    enum uint SPF_ASYNC = 1 << 0;
    enum uint SPF_PURGEBEFORESPEAK = 1 << 1;
    enum uint SPF_IS_FILENAME = 1 << 2;
    enum uint SPF_IS_XML = 1 << 3;
    enum uint SPF_IS_NOT_XML = 1 << 4;
    enum uint SPF_PERSIST_XML = 1 << 5;
    enum uint SPF_NLP_SPEAK_PUNC = 1 << 6;
    enum uint SPF_PARSE_SAPI = 1 << 7;
    enum uint SPF_PARSE_SSML = 1 << 8;
}

struct SpRunState {
    enum uint SPRS_DONE = 1 << 0;
    enum uint SPRS_IS_SPEAKING = 1 << 1;
}

enum SPVPRIORITY : int {
    SPVPRI_NORMAL = 0,
    SPVPRI_ALERT = 1,
    SPVPRI_OVER = 2,
}

enum SPEVENTENUM : ushort {
    SPEI_UNDEFINED = 0,
    SPEI_START_INPUT_STREAM = 1,
    SPEI_END_INPUT_STREAM = 2,
    SPEI_VOICE_CHANGE = 3,
    SPEI_TTS_BOOKMARK = 4,
    SPEI_WORD_BOUNDARY = 5,
    SPEI_PHONEME = 6,
    SPEI_SENTENCE_BOUNDARY = 7,
    SPEI_VISEME = 8,
    SPEI_TTS_AUDIO_LEVEL = 9,
    SPEI_SOUND_START = 34,
    SPEI_SOUND_END = 35,
    SPEI_PHRASE_START = 36,
    SPEI_RECOGNITION = 38,
    SPEI_HYPOTHESIS = 39,
    SPEI_FALSE_RECOGNITION = 43,
}

enum SPRECOSTATE : int {
    SPRST_INACTIVE = 0,
    SPRST_ACTIVE = 1,
    SPRST_ACTIVE_ALWAYS = 2,
    SPRST_INACTIVE_WITH_PURGE = 3,
}

enum SPGRAMMARSTATE : int {
    SPGS_ENABLED = 0,
    SPGS_DISABLED = 1,
    SPGS_EXCLUSIVE = 3,
}

enum SPRULESTATE : int {
    SPRS_INACTIVE = 0,
    SPRS_ACTIVE = 1,
    SPRS_ACTIVE_WITH_AUTO_PAUSE = 3,
    SPRS_ACTIVE_USER_DELIMITED = 4,
}

enum SPCONTEXTSTATE : int {
    SPCS_DISABLED = 0,
    SPCS_ENABLED = 1,
}

struct SpEventParamType {
    enum ushort SPET_LPARAM_IS_UNDEFINED = 0;
    enum ushort SPET_LPARAM_IS_TOKEN = 1;
    enum ushort SPET_LPARAM_IS_OBJECT = 2;
    enum ushort SPET_LPARAM_IS_POINTER = 3;
    enum ushort SPET_LPARAM_IS_STRING = 4;
}

enum uint SP_GETWHOLEPHRASE = 0xFFFF_FFFF;
enum byte SP_LOW_CONFIDENCE = -1;
enum byte SP_NORMAL_CONFIDENCE = 0;
enum byte SP_HIGH_CONFIDENCE = 1;

struct SPEVENT {
    ushort eEventId = 0;
    ushort elParamType = 0;
    uint ulStreamNum = 0;
    ulong ullAudioStreamOffset = 0;
    size_t wParam = 0;
    ptrdiff_t lParam = 0;
}

struct SPEVENTSOURCEINFO {
    ulong ullEventInterest = 0;
    ulong ullQueuedInterest = 0;
    uint ulCount = 0;
}

struct SPVOICESTATUS {
    uint ulCurrentStream = 0;
    uint ulLastStreamQueued = 0;
    int hrLastResult = HResult.S_OK;
    uint dwRunningState = SpRunState.SPRS_DONE;
    uint ulInputWordPos = 0;
    uint ulInputWordLen = 0;
    uint ulInputSentPos = 0;
    uint ulInputSentLen = 0;
    int lBookmarkId = 0;
    ushort PhonemeId = 0;
    ushort VisemeId = 0;
    uint dwReserved1 = 0;
    uint dwReserved2 = 0;
}

struct SPAUDIOSTATUS {
    int cbFreeBuffSpace = 0;
    uint cbNonBlockingIO = 0;
    int State = 0;
    ulong CurSeekPos = 0;
    ulong CurDevicePos = 0;
    uint dwAudioLevel = 0;
    uint dwReserved2 = 0;
}

struct SPRECOGNIZERSTATUS {
    SPAUDIOSTATUS AudioStatus;
    ulong ullRecognitionStreamPos = 0;
    uint ulStreamNumber = 0;
    uint ulNumActive = 0;
    Guid clsidEngine = CLSID.SpInprocRecognizer;
    uint cLangIDs = 1;
    ushort[20] aLangID = [0x0409, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    ulong ullRecognitionStreamTime = 0;
}

struct SPRECOCONTEXTSTATUS {
    int eInterference = 0;
    ushort[255] szRequestTypeOfUI = 0;
    uint dwReserved1 = 0;
    uint dwReserved2 = 0;
}

struct WAVEFORMATEX {
    ushort wFormatTag = 1;
    ushort nChannels = 1;
    uint nSamplesPerSec = 22050;
    uint nAvgBytesPerSec = 44100;
    ushort nBlockAlign = 2;
    ushort wBitsPerSample = 16;
    ushort cbSize = 0;
}

struct FILETIME {
    uint dwLowDateTime = 0;
    uint dwHighDateTime = 0;
}

struct SPPHRASERULE {
    const(wchar)* pszName = null;
    uint ulId = 0;
    uint ulFirstElement = 0;
    uint ulCountOfElements = 0;
    const(SPPHRASERULE)* pNextSibling = null;
    const(SPPHRASERULE)* pFirstChild = null;
    float SREngineConfidence = 0.0f;
    byte Confidence = SP_NORMAL_CONFIDENCE;
}

struct SPPHRASEELEMENT {
    uint ulAudioTimeOffset = 0;
    uint ulAudioSizeTime = 0;
    uint ulAudioStreamOffset = 0;
    uint ulAudioSizeBytes = 0;
    uint ulRetainedStreamOffset = 0;
    uint ulRetainedSizeBytes = 0;
    const(wchar)* pszDisplayText = null;
    const(wchar)* pszLexicalForm = null;
    const(wchar)* pszPronunciation = null;
    ubyte bDisplayAttributes = 0x02;
    byte RequiredConfidence = SP_NORMAL_CONFIDENCE;
    byte ActualConfidence = SP_NORMAL_CONFIDENCE;
    ubyte Reserved = 0;
    float SREngineConfidence = 0.0f;
}

struct SPPHRASE {
    uint cbSize = cast(uint) SPPHRASE.sizeof;
    ushort LangID = 0x0409;
    ushort wHomophoneGroupId = 0;
    ulong ullGrammarID = 0;
    ulong ftStartTime = 0;
    ulong ullAudioStreamPosition = 0;
    uint ulAudioSizeBytes = 0;
    uint ulRetainedSizeBytes = 0;
    uint ulAudioSizeTime = 0;
    SPPHRASERULE Rule;
    const(void)* pProperties = null;
    const(SPPHRASEELEMENT)* pElements = null;
    uint cReplacements = 0;
    const(void)* pReplacements = null;
    Guid SREngineID = CLSID.SpInprocRecognizer;
    uint ulSREnginePrivateDataSize = 0;
    const(ubyte)* pSREnginePrivateData = null;
}

struct SPRECORESULTTIMES {
    FILETIME ftStreamTime;
    ulong ullLength = 0;
    uint dwTickCount = 0;
    ulong ullStart = 0;
}

extern (Windows) @nogc nothrow {
    alias FnQueryInterface = int function(void* self, const Guid* riid, void** ppv);
    alias FnAddRef = uint function(void* self);
    alias FnRelease = uint function(void* self);
    alias FnCreateInstance = int function(void* self, void* pUnkOuter, const Guid* riid, void** ppv);
    alias FnLockServer = int function(void* self, DllBool fLock);

    alias FnNotifySinkNotify = int function(void* self);
    alias FnNotifyCallbackMethod = int function(void* self, size_t wParam, ptrdiff_t lParam);
    alias FnNotifyCallbackFn = void function(size_t wParam, ptrdiff_t lParam);

    alias FnSetNotifySink = int function(void* self, void* pNotifySink);
    alias FnSetNotifyWindowMessage = int function(void* self, void* hWnd, uint Msg, size_t wParam, ptrdiff_t lParam);
    alias FnSetNotifyCallbackFunction = int function(void* self, void* pfnCallback, size_t wParam, ptrdiff_t lParam);
    alias FnSetNotifyCallbackInterface = int function(void* self, void* pSpCallback, size_t wParam, ptrdiff_t lParam);
    alias FnSetNotifyWin32Event = int function(void* self);
    alias FnWaitForNotifyEvent = int function(void* self, uint dwMilliseconds);
    alias FnGetNotifyEventHandle = void* function(void* self);

    alias FnSetInterest = int function(void* self, ulong ullEventInterest, ulong ullQueuedInterest);
    alias FnGetEvents = int function(void* self, uint ulCount, SPEVENT* pEventArray, uint* pulFetched);
    alias FnGetInfo = int function(void* self, SPEVENTSOURCEINFO* pInfo);

    // ISpVoice
    alias FnSetOutput = int function(void* self, void* pUnkOutput, DllBool fAllowFormatChanges);
    alias FnGetOutPtr = int function(void* self, void** pp);
    alias FnPause0 = int function(void* self);
    alias FnResume0 = int function(void* self);
    alias FnSetVoice = int function(void* self, void* pToken);
    alias FnSpeak = int function(void* self, const(wchar)* pwcs, uint dwFlags, uint* pulStreamNumber);
    alias FnSpeakStream = int function(void* self, void* pStream, uint dwFlags, uint* pulStreamNumber);
    alias FnGetVoiceStatus = int function(void* self, SPVOICESTATUS* pStatus, wchar** ppszLastBookmark);
    alias FnSkip = int function(void* self, const(wchar)* pItemType, int lNumItems, uint* pulNumSkipped);
    alias FnSetPriority = int function(void* self, SPVPRIORITY ePriority);
    alias FnGetPriority = int function(void* self, SPVPRIORITY* pePriority);
    alias FnSetAlertBoundary = int function(void* self, SPEVENTENUM eBoundary);
    alias FnGetAlertBoundary = int function(void* self, SPEVENTENUM* peBoundary);
    alias FnSetRate = int function(void* self, int RateAdjust);
    alias FnGetRate = int function(void* self, int* pRateAdjust);
    alias FnSetVolume = int function(void* self, ushort usVolume);
    alias FnGetVolume = int function(void* self, ushort* pusVolume);
    alias FnWaitUntilDone = int function(void* self, uint msTimeout);
    alias FnSetSyncSpeakTimeout = int function(void* self, uint msTimeout);
    alias FnGetSyncSpeakTimeout = int function(void* self, uint* pmsTimeout);
    alias FnIsUISupported = int function(void* self, const(wchar)* pszTypeOfUI, void* pvExtraData, uint cbExtraData, DllBool* pfSupported);
    alias FnDisplayUI = int function(void* self, void* hwndParent, const(wchar)* pszTitle, const(wchar)* pszTypeOfUI, void* pvExtraData, uint cbExtraData);

    // IEnumSpObjectTokens
    alias FnEnumNext = int function(void* self, uint celt, void** rgelt, uint* pceltFetched);
    alias FnEnumSkip = int function(void* self, uint celt);
    alias FnEnumReset = int function(void* self);
    alias FnEnumClone = int function(void* self, void** ppEnum);
    alias FnEnumItem = int function(void* self, uint index, void** ppToken);
    alias FnEnumGetCount = int function(void* self, uint* pCount);

    // ISpDataKey / ISpObjectToken / ISpObjectTokenCategory
    alias FnDKSetData = int function(void* self, const(wchar)* pszValueName, uint cbData, const(ubyte)* pData);
    alias FnDKGetData = int function(void* self, const(wchar)* pszValueName, uint* pcbData, ubyte* pData);
    alias FnDKSetStringValue = int function(void* self, const(wchar)* pszValueName, const(wchar)* pszValue);
    alias FnDKGetStringValue = int function(void* self, const(wchar)* pszValueName, wchar** ppszValue);
    alias FnDKSetDWORD = int function(void* self, const(wchar)* pszValueName, uint dwValue);
    alias FnDKGetDWORD = int function(void* self, const(wchar)* pszValueName, uint* pdwValue);
    alias FnDKOpenKey = int function(void* self, const(wchar)* pszSubKeyName, void** ppSubKey);
    alias FnDKDeleteKey = int function(void* self, const(wchar)* pszSubKeyName);
    alias FnDKEnum = int function(void* self, uint index, wchar** ppszName);

    alias FnTokenSetId = int function(void* self, const(wchar)* pszCategoryId, const(wchar)* pszTokenId, DllBool fCreateIfNotExist);
    alias FnTokenGetId = int function(void* self, wchar** ppszCoMemTokenId);
    alias FnTokenCreateInstance = int function(void* self, void* pUnkOuter, uint dwClsContext, const Guid* riid, void** ppvObject);
    alias FnTokenGetStorage = int function(void* self, const Guid* clsidCaller, const(wchar)* pszKeyName, const(wchar)* pszFileName, uint nFolder, wchar** ppszFilePath);
    alias FnTokenRmStorage = int function(void* self, const Guid* clsidCaller, const(wchar)* pszKeyName, DllBool fDeleteFile);
    alias FnTokenRemove = int function(void* self, const Guid* pclsidCaller);
    alias FnTokenIsUISup = int function(void* self, const(wchar)* pszTypeOfUI, void* pvExtraData, uint cbExtraData, void* punkObject, DllBool* pfSupported);
    alias FnTokenDispUI = int function(void* self, void* hwndParent, const(wchar)* pszTitle, const(wchar)* pszTypeOfUI, void* pvExtraData, uint cbExtraData, void* punkObject);
    alias FnTokenMatchesAttr = int function(void* self, const(wchar)* pszAttributes, DllBool* pfMatches);

    alias FnCatSetId = int function(void* self, const(wchar)* pszCategoryId, DllBool fCreateIfNotExist);
    alias FnCatGetDataKey = int function(void* self, int spdkl, void** ppDataKey);
    alias FnCatEnumTokens = int function(void* self, const(wchar)* pszReqAttribs, const(wchar)* pszOptAttribs, void** ppEnum);
    alias FnCatSetDefToken = int function(void* self, const(wchar)* pszTokenId);
    alias FnCatGetDefToken = int function(void* self, wchar** ppszTokenId);

    // ISpPhrase / ISpRecoResult
    alias FnGetPhrase = int function(void* self, SPPHRASE** ppCoMemPhrase);
    alias FnGetSerializedPhrase = int function(void* self, void** ppCoMemPhrase);
    alias FnGetText = int function(void* self, uint ulStart, uint ulCount, DllBool fUseTextReplacements, wchar** ppszCoMemText, ubyte* pbDisplayAttributes);
    alias FnDiscard = int function(void* self, uint dwValueTypes);
    alias FnGetResultTimes = int function(void* self, SPRECORESULTTIMES* pTimes);
    alias FnGetAlternates = int function(void* self, uint ulStartElement, uint cElements, uint ulRequestCount, void** ppPhrases, uint* pcPhrasesReturned);
    alias FnGetAudio = int function(void* self, uint ulStartElement, uint cElements, void** ppStream);
    alias FnSpeakAudio = int function(void* self, uint ulStartElement, uint cElements, uint dwFlags, uint* pulStreamNumber);
    alias FnSerialize = int function(void* self, void** ppCoMemSerializedResult);
    alias FnScaleAudio = int function(void* self, const Guid* pAudioFormatId, const WAVEFORMATEX* pWaveFormatEx);

    // ISpRecoGrammar
    alias FnResetGrammar = int function(void* self, ushort NewLanguage);
    alias FnGetRule = int function(void* self, const(wchar)* pszRuleName, uint dwRuleId, uint dwAttributes, DllBool fCreateIfNotExist, void** phInitialState);
    alias FnClearRule = int function(void* self, void* hState);
    alias FnCreateNewState = int function(void* self, void* hState, void** phState);
    alias FnAddWordTransition = int function(void* self, void* hFromState, void* hToState, const(wchar)* psz, const(wchar)* pszSeparators, int eWordType, float Weight, const void* pPropInfo);
    alias FnAddRuleTransition = int function(void* self, void* hFromState, void* hToState, void* hRule, float Weight, const void* pPropInfo);
    alias FnAddResource = int function(void* self, void* hRuleState, const(wchar)* pszResourceName, const(wchar)* pszResourceValue);
    alias FnCommit = int function(void* self, uint dwReserved);
    alias FnGetGrammarId = int function(void* self, ulong* pullGrammarId);
    alias FnLoadCmdFromFile = int function(void* self, const(wchar)* pszFileName, int Options);
    alias FnLoadCmdFromObject = int function(void* self, const Guid* rcid, const(wchar)* pszGrammarName, int Options);
    alias FnLoadCmdFromResource = int function(void* self, void* hModule, const(wchar)* pszResourceName, const(wchar)* pszResourceType, ushort wLanguage, int Options);
    alias FnLoadCmdFromMemory = int function(void* self, const void* pGrammar, int Options);
    alias FnLoadCmdFromProp = int function(void* self, const Guid* rguidParam, const(wchar)* pszStringParam, const void* pvDataParam, uint cbDataSize, int Options);
    alias FnSetRuleState = int function(void* self, const(wchar)* pszName, void* pReserved, SPRULESTATE NewState);
    alias FnSetRuleIdState = int function(void* self, uint ulRuleId, SPRULESTATE NewState);
    alias FnLoadDictation = int function(void* self, const(wchar)* pszTopicName, int Options);
    alias FnUnloadDictation = int function(void* self);
    alias FnSetDictationState = int function(void* self, SPRULESTATE NewState);
    alias FnSetWordSeqData = int function(void* self, const(wchar)* pText, uint cchText, const void* pInfo);
    alias FnSetTextSelection = int function(void* self, const void* pInfo);
    alias FnIsPronounceable = int function(void* self, const(wchar)* pszWord, int* pWordPronounceable);
    alias FnSetGrammarState = int function(void* self, SPGRAMMARSTATE eGrammarState);
    alias FnSaveCmd = int function(void* self, void* pStream, wchar** ppszCoMemErrorText);
    alias FnGetGrammarState = int function(void* self, SPGRAMMARSTATE* peGrammarState);

    // ISpRecoContext
    alias FnCreateGrammar = int function(void* self, ulong ullGrammarId, void** ppGrammar);
    alias FnGetRecoContextStatus = int function(void* self, SPRECOCONTEXTSTATUS* pStatus);
    alias FnGetMaxAlternates = int function(void* self, uint* pcAlternates);
    alias FnSetMaxAlternates = int function(void* self, uint cAlternates);
    alias FnSetAudioOptions = int function(void* self, int Options, const Guid* pAudioFormatId, const WAVEFORMATEX* pWaveFormatEx);
    alias FnGetAudioOptions = int function(void* self, int* pOptions, Guid* pAudioFormatId, WAVEFORMATEX** ppCoMemWF);
    alias FnDeserializeResult = int function(void* self, const void* pSerializedResult, void** ppResult);
    alias FnBookmark = int function(void* self, int Options, ulong ullStreamPosition, ptrdiff_t lparamEvent);
    alias FnSetAdaptationData = int function(void* self, const(wchar)* pAdaptationData, uint cch);
    alias FnCtxPauseResume = int function(void* self, uint dwReserved);
    alias FnCtxSetVoice = int function(void* self, void* pVoice, DllBool fAllowFormatChanges);
    alias FnSetVoicePurgeEvent = int function(void* self, ulong ullEventInterest);
    alias FnGetVoicePurgeEvent = int function(void* self, ulong* pullEventInterest);
    alias FnSetContextState = int function(void* self, SPCONTEXTSTATE eContextState);
    alias FnGetContextState = int function(void* self, SPCONTEXTSTATE* peContextState);

    // ISpRecognizer
    alias FnSetPropertyNum = int function(void* self, const(wchar)* pName, int lValue);
    alias FnGetPropertyNum = int function(void* self, const(wchar)* pName, int* plValue);
    alias FnSetPropertyString = int function(void* self, const(wchar)* pName, const(wchar)* pValue);
    alias FnGetPropertyString = int function(void* self, const(wchar)* pName, wchar** ppCoMemValue);
    alias FnCreateRecoContext = int function(void* self, void** ppNewCtxt);
    alias FnIsSharedInstance = int function(void* self);
    alias FnGetRecoState = int function(void* self, SPRECOSTATE* pState);
    alias FnSetRecoState = int function(void* self, SPRECOSTATE NewState);
    alias FnGetRecoStatus = int function(void* self, SPRECOGNIZERSTATUS* pStatus);
    alias FnGetRecoFormat = int function(void* self, int WaveFormatType, Guid* pFormatId, WAVEFORMATEX** ppCoMemWFEX);
    alias FnEmulateRecognition = int function(void* self, void* pPhrase);
}

struct IUnknownVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
}
struct IUnknown { const(IUnknownVtbl)* lpVtbl; }
static assert(IUnknownVtbl.sizeof == 3 * (void*).sizeof);

struct IClassFactoryVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnCreateInstance CreateInstance;
    FnLockServer LockServer;
}
struct IClassFactory { const(IClassFactoryVtbl)* lpVtbl; }
static assert(IClassFactoryVtbl.sizeof == 5 * (void*).sizeof);

struct ISpNotifySinkVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnNotifySinkNotify Notify;
}
struct ISpNotifySink { const(ISpNotifySinkVtbl)* lpVtbl; }
static assert(ISpNotifySinkVtbl.sizeof == 4 * (void*).sizeof);

struct ISpNotifyCallbackVtbl {
    FnNotifyCallbackMethod NotifyCallback;
}
struct ISpNotifyCallback { const(ISpNotifyCallbackVtbl)* lpVtbl; }
static assert(ISpNotifyCallbackVtbl.sizeof == 1 * (void*).sizeof);

struct ISpVoiceVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnSetNotifySink SetNotifySink;
    FnSetNotifyWindowMessage SetNotifyWindowMessage;
    FnSetNotifyCallbackFunction SetNotifyCallbackFunction;
    FnSetNotifyCallbackInterface SetNotifyCallbackInterface;
    FnSetNotifyWin32Event SetNotifyWin32Event;
    FnWaitForNotifyEvent WaitForNotifyEvent;
    FnGetNotifyEventHandle GetNotifyEventHandle;
    FnSetInterest SetInterest;
    FnGetEvents GetEvents;
    FnGetInfo GetInfo;
    FnSetOutput SetOutput;
    FnGetOutPtr GetOutputObjectToken;
    FnGetOutPtr GetOutputStream;
    FnPause0 Pause;
    FnResume0 Resume;
    FnSetVoice SetVoice;
    FnGetOutPtr GetVoice;
    FnSpeak Speak;
    FnSpeakStream SpeakStream;
    FnGetVoiceStatus GetStatus;
    FnSkip Skip;
    FnSetPriority SetPriority;
    FnGetPriority GetPriority;
    FnSetAlertBoundary SetAlertBoundary;
    FnGetAlertBoundary GetAlertBoundary;
    FnSetRate SetRate;
    FnGetRate GetRate;
    FnSetVolume SetVolume;
    FnGetVolume GetVolume;
    FnWaitUntilDone WaitUntilDone;
    FnSetSyncSpeakTimeout SetSyncSpeakTimeout;
    FnGetSyncSpeakTimeout GetSyncSpeakTimeout;
    FnIsUISupported IsUISupported;
    FnDisplayUI DisplayUI;
}
static assert(ISpVoiceVtbl.sizeof == 37 * (void*).sizeof);

struct IEnumSpObjectTokensVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnEnumNext Next;
    FnEnumSkip Skip;
    FnEnumReset Reset;
    FnEnumClone Clone;
    FnEnumItem Item;
    FnEnumGetCount GetCount;
}
static assert(IEnumSpObjectTokensVtbl.sizeof == 9 * (void*).sizeof);

struct ISpObjectTokenVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnDKSetData SetData;
    FnDKGetData GetData;
    FnDKSetStringValue SetStringValue;
    FnDKGetStringValue GetStringValue;
    FnDKSetDWORD SetDWORD;
    FnDKGetDWORD GetDWORD;
    FnDKOpenKey OpenKey;
    FnDKOpenKey CreateKey;
    FnDKDeleteKey DeleteKey;
    FnDKDeleteKey DeleteValue;
    FnDKEnum EnumKeys;
    FnDKEnum EnumValues;
    FnTokenSetId SetId;
    FnTokenGetId GetId;
    FnGetOutPtr GetCategory;
    FnTokenCreateInstance CreateInstance;
    FnTokenGetStorage GetStorageFileName;
    FnTokenRmStorage RemoveStorageFileName;
    FnTokenRemove Remove;
    FnTokenIsUISup IsUISupported;
    FnTokenDispUI DisplayUI;
    FnTokenMatchesAttr MatchesAttributes;
}
static assert(ISpObjectTokenVtbl.sizeof == 25 * (void*).sizeof);

struct ISpObjectTokenCategoryVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnDKSetData SetData;
    FnDKGetData GetData;
    FnDKSetStringValue SetStringValue;
    FnDKGetStringValue GetStringValue;
    FnDKSetDWORD SetDWORD;
    FnDKGetDWORD GetDWORD;
    FnDKOpenKey OpenKey;
    FnDKOpenKey CreateKey;
    FnDKDeleteKey DeleteKey;
    FnDKDeleteKey DeleteValue;
    FnDKEnum EnumKeys;
    FnDKEnum EnumValues;
    FnCatSetId SetId;
    FnTokenGetId GetId;
    FnCatGetDataKey GetDataKey;
    FnCatEnumTokens EnumTokens;
    FnCatSetDefToken SetDefaultTokenId;
    FnCatGetDefToken GetDefaultTokenId;
}
static assert(ISpObjectTokenCategoryVtbl.sizeof == 21 * (void*).sizeof);

struct ISpPhraseVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnGetPhrase GetPhrase;
    FnGetSerializedPhrase GetSerializedPhrase;
    FnGetText GetText;
    FnDiscard Discard;
}
static assert(ISpPhraseVtbl.sizeof == 7 * (void*).sizeof);

struct ISpRecoResultVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnGetPhrase GetPhrase;
    FnGetSerializedPhrase GetSerializedPhrase;
    FnGetText GetText;
    FnDiscard Discard;
    FnGetResultTimes GetResultTimes;
    FnGetAlternates GetAlternates;
    FnGetAudio GetAudio;
    FnSpeakAudio SpeakAudio;
    FnSerialize Serialize;
    FnScaleAudio ScaleAudio;
    FnGetOutPtr GetRecoContext;
}
static assert(ISpRecoResultVtbl.sizeof == 14 * (void*).sizeof);

struct ISpRecoGrammarVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnResetGrammar ResetGrammar;
    FnGetRule GetRule;
    FnClearRule ClearRule;
    FnCreateNewState CreateNewState;
    FnAddWordTransition AddWordTransition;
    FnAddRuleTransition AddRuleTransition;
    FnAddResource AddResource;
    FnCommit Commit;
    FnGetGrammarId GetGrammarId;
    FnGetOutPtr GetRecoContext;
    FnLoadCmdFromFile LoadCmdFromFile;
    FnLoadCmdFromObject LoadCmdFromObject;
    FnLoadCmdFromResource LoadCmdFromResource;
    FnLoadCmdFromMemory LoadCmdFromMemory;
    FnLoadCmdFromProp LoadCmdFromProprietaryGrammar;
    FnSetRuleState SetRuleState;
    FnSetRuleIdState SetRuleIdState;
    FnLoadDictation LoadDictation;
    FnUnloadDictation UnloadDictation;
    FnSetDictationState SetDictationState;
    FnSetWordSeqData SetWordSequenceData;
    FnSetTextSelection SetTextSelection;
    FnIsPronounceable IsPronounceable;
    FnSetGrammarState SetGrammarState;
    FnSaveCmd SaveCmd;
    FnGetGrammarState GetGrammarState;
}
static assert(ISpRecoGrammarVtbl.sizeof == 29 * (void*).sizeof);

struct ISpRecoContextVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnSetNotifySink SetNotifySink;
    FnSetNotifyWindowMessage SetNotifyWindowMessage;
    FnSetNotifyCallbackFunction SetNotifyCallbackFunction;
    FnSetNotifyCallbackInterface SetNotifyCallbackInterface;
    FnSetNotifyWin32Event SetNotifyWin32Event;
    FnWaitForNotifyEvent WaitForNotifyEvent;
    FnGetNotifyEventHandle GetNotifyEventHandle;
    FnSetInterest SetInterest;
    FnGetEvents GetEvents;
    FnGetInfo GetInfo;
    FnGetOutPtr GetRecognizer;
    FnCreateGrammar CreateGrammar;
    FnGetRecoContextStatus GetStatus;
    FnGetMaxAlternates GetMaxAlternates;
    FnSetMaxAlternates SetMaxAlternates;
    FnSetAudioOptions SetAudioOptions;
    FnGetAudioOptions GetAudioOptions;
    FnDeserializeResult DeserializeResult;
    FnBookmark Bookmark;
    FnSetAdaptationData SetAdaptationData;
    FnCtxPauseResume Pause;
    FnCtxPauseResume Resume;
    FnCtxSetVoice SetVoice;
    FnGetOutPtr GetVoice;
    FnSetVoicePurgeEvent SetVoicePurgeEvent;
    FnGetVoicePurgeEvent GetVoicePurgeEvent;
    FnSetContextState SetContextState;
    FnGetContextState GetContextState;
}
static assert(ISpRecoContextVtbl.sizeof == 31 * (void*).sizeof);

struct ISpRecognizerVtbl {
    FnQueryInterface QueryInterface;
    FnAddRef AddRef;
    FnRelease Release;
    FnSetPropertyNum SetPropertyNum;
    FnGetPropertyNum GetPropertyNum;
    FnSetPropertyString SetPropertyString;
    FnGetPropertyString GetPropertyString;
    FnSetVoice SetRecognizer;
    FnGetOutPtr GetRecognizer;
    FnSetOutput SetInput;
    FnGetOutPtr GetInputObjectToken;
    FnGetOutPtr GetInputStream;
    FnCreateRecoContext CreateRecoContext;
    FnGetOutPtr GetRecoProfile;
    FnSetVoice SetRecoProfile;
    FnIsSharedInstance IsSharedInstance;
    FnGetRecoState GetRecoState;
    FnSetRecoState SetRecoState;
    FnGetRecoStatus GetStatus;
    FnGetRecoFormat GetFormat;
    FnIsUISupported IsUISupported;
    FnDisplayUI DisplayUI;
    FnEmulateRecognition EmulateRecognition;
}
static assert(ISpRecognizerVtbl.sizeof == 23 * (void*).sizeof);

unittest {
    assert(CLSID.SpVoice.eql(CLSID.SpVoice));
    assert(!CLSID.SpInprocRecognizer.eql(CLSID.SpSharedRecognizer));
    ComRefCount rc;
    assert(rc.addRef() == 2);
    assert(rc.release() == 1);
}
