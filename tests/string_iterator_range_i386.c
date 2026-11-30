typedef struct { char *data; } String;

extern void construct(String *, const char *, unsigned, const void *) __asm__("__ZNSsC1EPKcmRKSaIcE");
extern void copy(String *, const String *) __asm__("__ZNSsC1ERKSs");
extern void destroy(String *) __asm__("__ZNSsD1Ev");
extern char *begin(const String *) __asm__("__ZNKSs9_M_ibeginEv");
extern char *end(const String *) __asm__("__ZNKSs7_M_iendEv");
extern String *replace_const(String *, char *, char *, const char *, const char *)
    __asm__("__ZNSs7replaceEN9__gnu_cxx17__normal_iteratorIPcSsEES2_NS0_IPKcSsEES5_");
extern String *replace_mutable(String *, char *, char *, char *, char *)
    __asm__("__ZNSs7replaceEN9__gnu_cxx17__normal_iteratorIPcSsEES2_S1_S1_");
extern int memcmp(const void *, const void *, unsigned);

int main(void)
{
    String value, shared;
    const char original[] = "ab\0def";
    const char insertion[] = "XY";
    construct(&value, original, sizeof original - 1, 0);
    copy(&shared, &value);
    if (begin(&value) != begin(&shared) || end(&value) - begin(&value) != 6) return 1;
    if (replace_const(&value, begin(&value) + 1, end(&value) - 1, insertion, insertion + 2) != &value) return 2;
    if (memcmp(begin(&value), "aXYf", 5) || memcmp(begin(&shared), original, sizeof original)) return 3;
    if (replace_mutable(&value, end(&value), end(&value), begin(&value), end(&value)) != &value) return 4;
    if (end(&value) - begin(&value) != 8 || memcmp(begin(&value), "aXYfaXYf", 9)) return 5;
    destroy(&shared);
    destroy(&value);
    return 0;
}
