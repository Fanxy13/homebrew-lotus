// lotus – Keychain for iOS apps that /ios mac turned into Mac apps.
//
// iOS apps keep logins and tokens in the Keychain. An app signed on this Mac (ad hoc, no Apple ID) may not use it:
// every SecItem call ends with errSecMissingEntitlement (-34018) or finds nothing, and logins are lost or fail.
// This library is linked into the converted app and answers the SecItem calls itself, from a file in the app's own
// container: ~/Library/Containers/<app>/Data/Library/Lotus/keychain.plist (0600). Keys and certificates are kept
// as their external representation; SecKeyCreateRandomKey keeps a "permanent" key there too.
//
// Built by /ios mac (lib/ios/mac.zsh, _iosm_support_lib) together with groups.m into LotusSupport.dylib, once:
//   xcrun clang -target arm64-apple-ios14.0-macabi -dynamiclib -O2 -fobjc-arc keychain.c groups.m
//     -framework Foundation -framework Security -framework CoreFoundation
//     -install_name @executable_path/Frameworks/LotusSupport.dylib
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

#define INTERPOSE(replacement, original)                                                                  \
  __attribute__((used)) static struct { const void *r; const void *o; } _lotus_interpose_##original     \
      __attribute__((section("__DATA,__interpose"))) = { (const void *)&replacement, (const void *)&original };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static CFMutableArrayRef items;          // CFMutableDictionaryRef each: the attributes, "v_Data", "lotus_id"
static char store_path[1024];
static CFStringRef ID_KEY = CFSTR("lotus_id");
static CFStringRef REF_KEY = CFSTR("lotus_ref");    // "key" or "cert": v_Data holds the external representation

// ── the file ──────────────────────────────────────────────────

static void store_load(void) {
  if (items) return;
  items = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
  CFURLRef home = CFCopyHomeDirectoryURL();
  char dir[900] = "";
  if (home) { CFURLGetFileSystemRepresentation(home, true, (UInt8 *)dir, sizeof dir); CFRelease(home); }
  if (!*dir) { const char *h = getenv("HOME"); snprintf(dir, sizeof dir, "%s", h ? h : "/tmp"); }
  char lib[1000];
  snprintf(lib, sizeof lib, "%s/Library/Lotus", dir);
  mkdir(lib, 0700);
  snprintf(store_path, sizeof store_path, "%s/keychain.plist", lib);
  FILE *f = fopen(store_path, "rb");
  if (!f) return;
  CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
  UInt8 buf[65536];
  size_t n;
  while ((n = fread(buf, 1, sizeof buf, f)) > 0) CFDataAppendBytes(data, buf, (CFIndex)n);
  fclose(f);
  CFPropertyListRef pl = CFPropertyListCreateWithData(NULL, data, kCFPropertyListMutableContainersAndLeaves, NULL, NULL);
  CFRelease(data);
  if (pl && CFGetTypeID(pl) == CFArrayGetTypeID()) {
    for (CFIndex i = 0; i < CFArrayGetCount(pl); i++) {
      CFTypeRef it = CFArrayGetValueAtIndex(pl, i);
      if (CFGetTypeID(it) == CFDictionaryGetTypeID()) CFArrayAppendValue(items, it);
    }
  }
  if (pl) CFRelease(pl);
}

static void store_save(void) {
  CFDataRef data = CFPropertyListCreateData(NULL, items, kCFPropertyListBinaryFormat_v1_0, 0, NULL);
  if (!data) return;
  char tmp[1100];
  snprintf(tmp, sizeof tmp, "%s.%d.tmp", store_path, getpid());
  FILE *f = fopen(tmp, "wb");
  if (f) {
    fchmod(fileno(f), 0600);
    int ok = fwrite(CFDataGetBytePtr(data), 1, (size_t)CFDataGetLength(data), f) == (size_t)CFDataGetLength(data);
    ok = (fclose(f) == 0) && ok;
    if (ok) rename(tmp, store_path); else unlink(tmp);
  }
  CFRelease(data);
}

// ── queries ───────────────────────────────────────────────────

static int is_true(CFTypeRef v) {
  if (!v) return 0;
  if (CFGetTypeID(v) == CFBooleanGetTypeID()) return CFBooleanGetValue(v);
  if (CFGetTypeID(v) == CFNumberGetTypeID()) { int n = 0; CFNumberGetValue(v, kCFNumberIntType, &n); return n != 0; }
  return 0;
}

static int has_prefix(CFStringRef s, const char *p) {
  char buf[16];
  if (!CFStringGetCString(s, buf, sizeof buf, kCFStringEncodingUTF8)) return 0;
  return strncmp(buf, p, strlen(p)) == 0;
}

// An attribute of the item – not a match option, a return flag, a use option or a value
static int is_attr(CFTypeRef k) {
  if (CFGetTypeID(k) != CFStringGetTypeID()) return 0;
  if (CFEqual(k, kSecValueData) || CFEqual(k, kSecValueRef) || CFEqual(k, kSecValuePersistentRef)) return 0;
  if (CFEqual(k, kSecUseDataProtectionKeychain) || CFEqual(k, kSecAttrAccessControl)) return 0;
  if (CFEqual(k, kSecAttrIsPermanent) || CFEqual(k, kSecAttrTokenID)) return 0;
  if (CFEqual(k, ID_KEY) || CFEqual(k, REF_KEY)) return 0;
  return !(has_prefix(k, "m_") || has_prefix(k, "r_") || has_prefix(k, "u_"));
}

// The attributes an item is told apart by (adding a second one with the same values is errSecDuplicateItem)
static const CFStringRef *primary_keys(CFTypeRef cls, int *n) {
  static CFStringRef genp[3], inet[8], key[5], cert[3];
  static int ready;
  if (!ready) {
    genp[0] = kSecAttrAccount; genp[1] = kSecAttrService; genp[2] = kSecAttrSynchronizable;
    inet[0] = kSecAttrAccount; inet[1] = kSecAttrSecurityDomain; inet[2] = kSecAttrServer; inet[3] = kSecAttrProtocol;
    inet[4] = kSecAttrAuthenticationType; inet[5] = kSecAttrPort; inet[6] = kSecAttrPath; inet[7] = kSecAttrSynchronizable;
    key[0] = kSecAttrKeyClass; key[1] = kSecAttrApplicationLabel; key[2] = kSecAttrApplicationTag; key[3] = kSecAttrKeyType;
    key[4] = kSecAttrKeySizeInBits;
    cert[0] = kSecAttrCertificateType; cert[1] = kSecAttrIssuer; cert[2] = kSecAttrSerialNumber;
    ready = 1;
  }
  if (cls && CFEqual(cls, kSecClassGenericPassword)) { *n = 3; return genp; }
  if (cls && CFEqual(cls, kSecClassInternetPassword)) { *n = 8; return inet; }
  if (cls && CFEqual(cls, kSecClassKey)) { *n = 5; return key; }
  if (cls && (CFEqual(cls, kSecClassCertificate) || CFEqual(cls, kSecClassIdentity))) { *n = 3; return cert; }
  *n = 0;
  return NULL;
}

static int sync_matches(CFTypeRef want, CFTypeRef have) {
  if (!want || CFEqual(want, kSecAttrSynchronizableAny)) return 1;
  return is_true(want) == is_true(have);
}

typedef struct { CFDictionaryRef q; CFMutableDictionaryRef item; int ok; } match_ctx;

static void match_one(const void *k, const void *v, void *ctx) {
  match_ctx *m = ctx;
  if (!m->ok || !is_attr(k)) return;
  if (CFEqual(k, kSecAttrAccessGroup) || CFEqual(k, kSecAttrAccessible)) return;   // one app, one store
  CFTypeRef have = CFDictionaryGetValue(m->item, k);
  if (CFEqual(k, kSecAttrSynchronizable)) { if (!sync_matches(v, have)) m->ok = 0; return; }
  if (!have || !CFEqual(have, v)) m->ok = 0;
}

static int matches(CFDictionaryRef q, CFMutableDictionaryRef item) {
  CFTypeRef cls = CFDictionaryGetValue(q, kSecClass);
  if (!cls || !CFEqual(cls, CFDictionaryGetValue(item, kSecClass) ?: CFSTR(""))) return 0;
  CFTypeRef pref = CFDictionaryGetValue(q, kSecValuePersistentRef);
  if (pref && !CFEqual(pref, CFDictionaryGetValue(item, ID_KEY) ?: CFSTR(""))) return 0;
  if (!CFDictionaryContainsKey(q, kSecAttrSynchronizable) && is_true(CFDictionaryGetValue(item, kSecAttrSynchronizable))) return 0;
  match_ctx m = { q, item, 1 };
  CFDictionaryApplyFunction(q, match_one, &m);
  return m.ok;
}

// The items a query asks for → new array; limit 0 = all
static CFMutableArrayRef find(CFDictionaryRef q, CFIndex limit) {
  CFMutableArrayRef out = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
  for (CFIndex i = 0; i < CFArrayGetCount(items); i++) {
    CFMutableDictionaryRef it = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(items, i);
    if (matches(q, it)) {
      CFArrayAppendValue(out, it);
      if (limit && CFArrayGetCount(out) >= limit) break;
    }
  }
  return out;
}

static CFIndex query_limit(CFDictionaryRef q, CFIndex fallback) {
  CFTypeRef l = CFDictionaryGetValue(q, kSecMatchLimit);
  if (!l) return fallback;
  if (CFEqual(l, kSecMatchLimitAll)) return 0;
  if (CFEqual(l, kSecMatchLimitOne)) return 1;
  if (CFGetTypeID(l) == CFNumberGetTypeID()) { long n = 1; CFNumberGetValue(l, kCFNumberLongType, &n); return n > 0 ? n : 0; }
  return fallback;
}

// ── values that are objects: keys and certificates ───────────

static CFTypeRef make_ref(CFDictionaryRef it) {
  CFTypeRef kind = CFDictionaryGetValue(it, REF_KEY);
  CFDataRef data = CFDictionaryGetValue(it, kSecValueData);
  if (!kind || !data) return NULL;
  if (CFEqual(kind, CFSTR("cert"))) return SecCertificateCreateWithData(NULL, data);
  CFMutableDictionaryRef a = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFTypeRef v;
  if ((v = CFDictionaryGetValue(it, kSecAttrKeyType))) CFDictionarySetValue(a, kSecAttrKeyType, v);
  if ((v = CFDictionaryGetValue(it, kSecAttrKeyClass))) CFDictionarySetValue(a, kSecAttrKeyClass, v);
  if ((v = CFDictionaryGetValue(it, kSecAttrKeySizeInBits))) CFDictionarySetValue(a, kSecAttrKeySizeInBits, v);
  SecKeyRef key = SecKeyCreateWithData(data, a, NULL);
  CFRelease(a);
  return key;
}

// The value of kSecValueRef → its bytes and kind into the item; 0 when it is neither a key nor a certificate
static int take_ref(CFMutableDictionaryRef item, CFTypeRef ref) {
  if (CFGetTypeID(ref) == SecCertificateGetTypeID()) {
    CFDataRef d = SecCertificateCopyData((SecCertificateRef)ref);
    if (!d) return 0;
    CFDictionarySetValue(item, kSecValueData, d);
    CFDictionarySetValue(item, REF_KEY, CFSTR("cert"));
    CFRelease(d);
    return 1;
  }
  if (CFGetTypeID(ref) == SecKeyGetTypeID()) {
    CFDataRef d = SecKeyCopyExternalRepresentation((SecKeyRef)ref, NULL);
    CFDictionaryRef a = SecKeyCopyAttributes((SecKeyRef)ref);
    if (!d) { if (a) CFRelease(a); return 0; }
    CFDictionarySetValue(item, kSecValueData, d);
    CFDictionarySetValue(item, REF_KEY, CFSTR("key"));
    if (a) {
      CFTypeRef v;
      if ((v = CFDictionaryGetValue(a, kSecAttrKeyType)) && !CFDictionaryContainsKey(item, kSecAttrKeyType)) CFDictionarySetValue(item, kSecAttrKeyType, v);
      if ((v = CFDictionaryGetValue(a, kSecAttrKeyClass)) && !CFDictionaryContainsKey(item, kSecAttrKeyClass)) CFDictionarySetValue(item, kSecAttrKeyClass, v);
      if ((v = CFDictionaryGetValue(a, kSecAttrKeySizeInBits)) && !CFDictionaryContainsKey(item, kSecAttrKeySizeInBits)) CFDictionarySetValue(item, kSecAttrKeySizeInBits, v);
      if ((v = CFDictionaryGetValue(a, kSecAttrApplicationLabel)) && !CFDictionaryContainsKey(item, kSecAttrApplicationLabel)) CFDictionarySetValue(item, kSecAttrApplicationLabel, v);
      CFRelease(a);
    }
    CFRelease(d);
    return 1;
  }
  return 0;
}

// What the caller asked for, of one item → +1 object (or NULL when nothing is to be returned)
static CFTypeRef result_of(CFDictionaryRef q, CFDictionaryRef it) {
  int data = is_true(CFDictionaryGetValue(q, kSecReturnData)), attrs = is_true(CFDictionaryGetValue(q, kSecReturnAttributes));
  int ref = is_true(CFDictionaryGetValue(q, kSecReturnRef)), pref = is_true(CFDictionaryGetValue(q, kSecReturnPersistentRef));
  int is_obj = CFDictionaryContainsKey(it, REF_KEY);
  if (data + attrs + ref + pref == 0) return NULL;
  if (data + attrs + ref + pref == 1) {
    if (data) { CFTypeRef v = CFDictionaryGetValue(it, kSecValueData); return v ? CFRetain(v) : NULL; }
    if (pref) { CFTypeRef v = CFDictionaryGetValue(it, ID_KEY); return v ? CFRetain(v) : NULL; }
    if (ref && is_obj) return make_ref(it);
  }
  CFMutableDictionaryRef out = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFIndex n = CFDictionaryGetCount(it);
  const void **keys = malloc(sizeof(void *) * (size_t)n), **vals = malloc(sizeof(void *) * (size_t)n);
  CFDictionaryGetKeysAndValues(it, keys, vals);
  for (CFIndex i = 0; i < n; i++) if (is_attr(keys[i])) CFDictionarySetValue(out, keys[i], vals[i]);
  free(keys); free(vals);
  if (data && CFDictionaryGetValue(it, kSecValueData)) CFDictionarySetValue(out, kSecValueData, CFDictionaryGetValue(it, kSecValueData));
  if (pref && CFDictionaryGetValue(it, ID_KEY)) CFDictionarySetValue(out, kSecValuePersistentRef, CFDictionaryGetValue(it, ID_KEY));
  if (ref && is_obj) { CFTypeRef r = make_ref(it); if (r) { CFDictionarySetValue(out, kSecValueRef, r); CFRelease(r); } }
  return out;
}

static void set_now(CFMutableDictionaryRef item, CFStringRef key) {
  CFDateRef now = CFDateCreate(NULL, CFAbsoluteTimeGetCurrent());
  CFDictionarySetValue(item, key, now);
  CFRelease(now);
}

// The access group a real Keychain would report: <team>.<bundle id> – some apps read their team from it.
static CFStringRef default_group(void) {
  static CFStringRef group;
  if (group) return group;
  CFBundleRef b = CFBundleGetMainBundle();
  CFStringRef id = b ? CFBundleGetIdentifier(b) : NULL;
  CFTypeRef team = b ? CFBundleGetValueForInfoDictionaryKey(b, CFSTR("LotusTeamIdentifier")) : NULL;
  if (!team || CFGetTypeID(team) != CFStringGetTypeID()) team = CFSTR("LOTUS00000");
  group = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@.%@"), team, id ?: CFSTR("app"));
  return group;
}

// ── the four calls ────────────────────────────────────────────

static OSStatus lotus_SecItemAdd(CFDictionaryRef attrs, CFTypeRef *result) {
  if (result) *result = NULL;
  if (!attrs || !CFDictionaryGetValue(attrs, kSecClass)) return errSecParam;
  pthread_mutex_lock(&lock);
  store_load();
  CFMutableDictionaryRef item = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFIndex n = CFDictionaryGetCount(attrs);
  const void **keys = malloc(sizeof(void *) * (size_t)n), **vals = malloc(sizeof(void *) * (size_t)n);
  CFDictionaryGetKeysAndValues(attrs, keys, vals);
  for (CFIndex i = 0; i < n; i++) {
    if (!is_attr(keys[i])) continue;
    if (CFPropertyListIsValid(vals[i], kCFPropertyListBinaryFormat_v1_0)) CFDictionarySetValue(item, keys[i], vals[i]);
  }
  free(keys); free(vals);
  CFTypeRef data = CFDictionaryGetValue(attrs, kSecValueData), ref = CFDictionaryGetValue(attrs, kSecValueRef);
  OSStatus st = errSecSuccess;
  if (data && CFGetTypeID(data) == CFDataGetTypeID()) CFDictionarySetValue(item, kSecValueData, data);
  else if (ref && !take_ref(item, ref)) st = errSecParam;
  if (st == errSecSuccess) {
    if (!CFDictionaryContainsKey(item, kSecAttrAccessGroup)) CFDictionarySetValue(item, kSecAttrAccessGroup, default_group());
    if (!CFDictionaryContainsKey(item, kSecAttrAccessible)) CFDictionarySetValue(item, kSecAttrAccessible, kSecAttrAccessibleWhenUnlocked);
    // a second item with the same primary attributes?
    int np;
    const CFStringRef *pk = primary_keys(CFDictionaryGetValue(item, kSecClass), &np);
    for (CFIndex i = 0; i < CFArrayGetCount(items) && st == errSecSuccess; i++) {
      CFDictionaryRef it = CFArrayGetValueAtIndex(items, i);
      if (!CFEqual(CFDictionaryGetValue(it, kSecClass) ?: CFSTR(""), CFDictionaryGetValue(item, kSecClass))) continue;
      int same = np > 0;
      for (int j = 0; j < np && same; j++) {
        CFTypeRef a = CFDictionaryGetValue(it, pk[j]), b = CFDictionaryGetValue(item, pk[j]);
        if (CFEqual(pk[j], kSecAttrSynchronizable)) same = is_true(a) == is_true(b);
        else same = (!a && !b) || (a && b && CFEqual(a, b));
      }
      if (same) st = errSecDuplicateItem;
    }
  }
  if (st == errSecSuccess) {
    CFUUIDRef u = CFUUIDCreate(NULL);
    CFUUIDBytes ub = CFUUIDGetUUIDBytes(u);
    CFRelease(u);
    CFDataRef pid = CFDataCreate(NULL, (const UInt8 *)&ub, sizeof ub);
    CFDictionarySetValue(item, ID_KEY, pid);
    CFRelease(pid);
    set_now(item, kSecAttrCreationDate);
    set_now(item, kSecAttrModificationDate);
    CFArrayAppendValue(items, item);
    store_save();
    if (result) *result = result_of(attrs, item);
  }
  CFRelease(item);
  pthread_mutex_unlock(&lock);
  return st;
}

static OSStatus lotus_SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *result) {
  if (result) *result = NULL;
  if (!q || !CFDictionaryGetValue(q, kSecClass)) return errSecParam;
  pthread_mutex_lock(&lock);
  store_load();
  CFIndex limit = query_limit(q, 1);
  CFMutableArrayRef found = find(q, limit);
  OSStatus st = CFArrayGetCount(found) ? errSecSuccess : errSecItemNotFound;
  if (st == errSecSuccess && result) {
    if (limit == 1) {
      *result = result_of(q, CFArrayGetValueAtIndex(found, 0));
    } else {
      CFMutableArrayRef all = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
      for (CFIndex i = 0; i < CFArrayGetCount(found); i++) {
        CFTypeRef r = result_of(q, CFArrayGetValueAtIndex(found, i));
        if (r) { CFArrayAppendValue(all, r); CFRelease(r); }
      }
      *result = all;
    }
  }
  CFRelease(found);
  pthread_mutex_unlock(&lock);
  return st;
}

typedef struct { CFMutableDictionaryRef item; } update_ctx;

static void update_one(const void *k, const void *v, void *ctx) {
  update_ctx *u = ctx;
  if (CFEqual(k, kSecValueData)) { CFDictionarySetValue(u->item, k, v); return; }
  if (CFEqual(k, kSecValueRef)) { take_ref(u->item, v); return; }
  if (is_attr(k) && !CFEqual(k, kSecClass) && CFPropertyListIsValid(v, kCFPropertyListBinaryFormat_v1_0)) CFDictionarySetValue(u->item, k, v);
}

static OSStatus lotus_SecItemUpdate(CFDictionaryRef q, CFDictionaryRef changes) {
  if (!q || !changes || !CFDictionaryGetValue(q, kSecClass)) return errSecParam;
  pthread_mutex_lock(&lock);
  store_load();
  CFMutableArrayRef found = find(q, 0);
  OSStatus st = CFArrayGetCount(found) ? errSecSuccess : errSecItemNotFound;
  for (CFIndex i = 0; i < CFArrayGetCount(found); i++) {
    update_ctx u = { (CFMutableDictionaryRef)CFArrayGetValueAtIndex(found, i) };
    CFDictionaryApplyFunction(changes, update_one, &u);
    set_now(u.item, kSecAttrModificationDate);
  }
  if (st == errSecSuccess) store_save();
  CFRelease(found);
  pthread_mutex_unlock(&lock);
  return st;
}

static OSStatus lotus_SecItemDelete(CFDictionaryRef q) {
  if (!q || !CFDictionaryGetValue(q, kSecClass)) return errSecParam;
  pthread_mutex_lock(&lock);
  store_load();
  CFIndex removed = 0;
  for (CFIndex i = CFArrayGetCount(items) - 1; i >= 0; i--) {
    if (matches(q, (CFMutableDictionaryRef)CFArrayGetValueAtIndex(items, i))) { CFArrayRemoveValueAtIndex(items, i); removed++; }
  }
  if (removed) store_save();
  pthread_mutex_unlock(&lock);
  return removed ? errSecSuccess : errSecItemNotFound;
}

// A key that should live in the Keychain: made as a plain key (no Secure Enclave, it needs Apple's signature),
// then kept in the file with the attributes it was asked for.
static SecKeyRef lotus_SecKeyCreateRandomKey(CFDictionaryRef params, CFErrorRef *error) {
  if (!params) return SecKeyCreateRandomKey(params, error);
  CFDictionaryRef priv = CFDictionaryGetValue(params, kSecPrivateKeyAttrs);
  int permanent = is_true(CFDictionaryGetValue(params, kSecAttrIsPermanent)) ||
                  (priv && CFGetTypeID(priv) == CFDictionaryGetTypeID() && is_true(CFDictionaryGetValue(priv, kSecAttrIsPermanent)));
  int enclave = CFDictionaryContainsKey(params, kSecAttrTokenID);
  if (!permanent && !enclave) return SecKeyCreateRandomKey(params, error);
  CFMutableDictionaryRef p = CFDictionaryCreateMutableCopy(NULL, 0, params);
  CFDictionaryRemoveValue(p, kSecAttrIsPermanent);
  CFDictionaryRemoveValue(p, kSecAttrTokenID);
  CFDictionaryRemoveValue(p, kSecAttrAccessControl);
  CFMutableDictionaryRef privattrs = NULL;
  if (priv && CFGetTypeID(priv) == CFDictionaryGetTypeID()) {
    privattrs = CFDictionaryCreateMutableCopy(NULL, 0, priv);
    CFDictionaryRemoveValue(privattrs, kSecAttrIsPermanent);
    CFDictionaryRemoveValue(privattrs, kSecAttrAccessControl);
    CFDictionarySetValue(p, kSecPrivateKeyAttrs, privattrs);
  }
  if (enclave) {     // the Secure Enclave makes 256-bit EC keys: the same kind, in software
    CFDictionarySetValue(p, kSecAttrKeyType, kSecAttrKeyTypeECSECPrimeRandom);
    int bits = 256;
    CFNumberRef nb = CFNumberCreate(NULL, kCFNumberIntType, &bits);
    CFDictionarySetValue(p, kSecAttrKeySizeInBits, nb);
    CFRelease(nb);
  }
  SecKeyRef key = SecKeyCreateRandomKey(p, error);
  if (key && permanent) {
    CFMutableDictionaryRef add = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(add, kSecClass, kSecClassKey);
    CFDictionarySetValue(add, kSecAttrKeyClass, kSecAttrKeyClassPrivate);
    CFTypeRef v;
    if ((v = CFDictionaryGetValue(p, kSecAttrLabel))) CFDictionarySetValue(add, kSecAttrLabel, v);
    if ((v = CFDictionaryGetValue(p, kSecAttrApplicationTag))) CFDictionarySetValue(add, kSecAttrApplicationTag, v);
    if (privattrs) {
      if ((v = CFDictionaryGetValue(privattrs, kSecAttrLabel))) CFDictionarySetValue(add, kSecAttrLabel, v);
      if ((v = CFDictionaryGetValue(privattrs, kSecAttrApplicationTag))) CFDictionarySetValue(add, kSecAttrApplicationTag, v);
    }
    CFDictionarySetValue(add, kSecValueRef, key);
    lotus_SecItemAdd(add, NULL);
    CFRelease(add);
  }
  if (privattrs) CFRelease(privattrs);
  CFRelease(p);
  return key;
}

INTERPOSE(lotus_SecItemAdd, SecItemAdd)
INTERPOSE(lotus_SecItemCopyMatching, SecItemCopyMatching)
INTERPOSE(lotus_SecItemUpdate, SecItemUpdate)
INTERPOSE(lotus_SecItemDelete, SecItemDelete)
INTERPOSE(lotus_SecKeyCreateRandomKey, SecKeyCreateRandomKey)
