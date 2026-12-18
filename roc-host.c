#define _POSIX_C_SOURCE 200809L
#define PCRE2_CODE_UNIT_WIDTH 8
#include <jansson.h>
#include <pcre2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "roc_platform_abi.h"

static size_t row;
static size_t allocations;
static pcre2_code *patterns[4];

static _Noreturn void fail(const char *reason) {
    fprintf(stderr, "row %zu: %s\n", row, reason);
    exit(2);
}

void *roc_realloc(void *ptr, size_t len, size_t alignment) {
    if (alignment > _Alignof(max_align_t)) fail("unsupported alignment");
    if (!ptr) ++allocations;
    void *result = realloc(ptr, len ? len : 1);
    if (!result) fail("allocation failed");
    return result;
}

void *roc_alloc(size_t len, size_t alignment) {
    return roc_realloc(NULL, len, alignment);
}

void roc_dealloc(void *ptr, size_t alignment) {
    (void)alignment;
    if (ptr) --allocations;
    free(ptr);
}

void roc_dbg(const uint8_t *bytes, size_t len) {
    fwrite(bytes, 1, len, stderr);
    fputc('\n', stderr);
}

void roc_crashed(const uint8_t *bytes, size_t len) {
    roc_dbg(bytes, len);
    fail("Roc crashed");
}

void roc_expect_failed(const uint8_t *bytes, size_t len) {
    roc_dbg(bytes, len);
    fail("Roc expectation failed");
}

// Roc 0.1 List(U8) stores a reference count before the allocation.
// The low capacity bit distinguishes a slice's tagged base pointer.
static RocList bytes(const void *data, size_t len) {
    if (!len) return (RocList){0};
    if (len > SIZE_MAX / 2) fail("oversized list");
    size_t *refs = roc_alloc(sizeof *refs + len, _Alignof(size_t));
    *refs = 1;
    memcpy(refs + 1, data, len);
    return (RocList){refs + 1, len, len << 1};
}

// Hosted functions take ownership of their arguments. Zero means static.
static void release(RocList list) {
    if (!list.elements) return;
    uintptr_t tag = list.capacity_or_alloc_ptr;
    size_t *base = tag & 1 ? (size_t *)(tag & ~(uintptr_t)1) : list.elements;
    size_t *refs = base - 1;
    if (*refs && --*refs == 0) roc_dealloc(refs, _Alignof(size_t));
}

void compile_regex(uint8_t index, RocList source) {
    if (index >= sizeof patterns / sizeof *patterns || patterns[index]) fail("bad slot");
    int error;
    PCRE2_SIZE offset;
    patterns[index] = pcre2_compile(source.elements, source.length,
        PCRE2_EXTENDED | PCRE2_UTF, &error, &offset, NULL);
    release(source);
    if (!patterns[index]) {
        PCRE2_UCHAR reason[256];
        pcre2_get_error_message(error, reason, sizeof reason);
        fprintf(stderr, "regex byte %zu: %s\n", offset, reason);
        exit(2);
    }
}

RocList decode_string(RocList field) {
    const char *s = field.elements;
    if (field.length < 2 || s[0] != '"' || s[field.length-1] != '"') fail("expected string");
    json_t *value = json_loadb(s, field.length, JSON_DECODE_ANY | JSON_ALLOW_NUL, NULL);
    release(field);
    if (!json_is_string(value)) fail("invalid JSON string");
    RocList result = bytes(json_string_value(value), json_string_length(value));
    json_decref(value);
    return result;
}

static bool capture(pcre2_match_data *match, const char *name, RocList *result) {
    PCRE2_UCHAR *data;
    PCRE2_SIZE length;
    int rc = pcre2_substring_get_byname(match, (PCRE2_SPTR)name, &data, &length);
    if (rc == PCRE2_ERROR_UNSET) return false;
    if (rc) fail("missing capture");
    *result = bytes(data, length);
    pcre2_substring_free(data);
    return true;
}

HostRun match_regex(uint8_t index, RocList subject) {
    if (index >= sizeof patterns / sizeof *patterns || !patterns[index]) fail("bad slot");
    pcre2_code *re = patterns[index];
    pcre2_match_data *match = pcre2_match_data_create_from_pattern(re, NULL);
    if (!match) fail("allocation failed");
    PCRE2_SPTR input = subject.length ? subject.elements : (PCRE2_SPTR)"";
    int rc = pcre2_match(re, input, subject.length, 0, 0, match, NULL);
    if (rc < 0 && rc != PCRE2_ERROR_NOMATCH) fail("PCRE2 match failed");
    HostRun result = {.matched = rc >= 0};
    if (result.matched) {
        if (!capture(match, "local_part", &result.local) ||
            !capture(match, "domain", &result.domain) ||
            !capture(match, "addr_spec", &result.address)) fail("unset address capture");
        result.named = capture(match, "display_name", &result.display);
    }
    pcre2_match_data_free(match);
    release(subject);
    return result;
}

int main(void) {
    char *buffer = NULL;
    size_t capacity = 0;
    FILE *file = fopen("email.regex", "rb");
    if (!file) fail("missing regex");
    ssize_t len = getdelim(&buffer, &capacity, '\0', file);
    if (len <= 0 || !feof(file)) fail("invalid regex file");
    fclose(file);
    if (!roc_setup(bytes(buffer, len))) fail("invalid profile switches or encoding");
    if (allocations) fail("leaked Roc allocation during setup");

    int failed = 0;
    while ((len = getline(&buffer, &capacity, stdin)) != -1) {
        ++row;
        if (buffer[len-1] == '\n') {
            --len;
            if (len && buffer[len-1] == '\r') --len;
        }
        uint8_t status = roc_check(bytes(buffer, len));
        if (status > 1) fail("invalid case");
        if (allocations) fail("leaked Roc allocation during check");
        printf("%s %zu\n", status ? "FAIL" : "ok", row);
        failed |= status;
    }
    if (!row || !feof(stdin)) fail("empty or unreadable corpus");
    free(buffer);
    for (size_t i = 0; i < sizeof patterns / sizeof *patterns; ++i) pcre2_code_free(patterns[i]);
    return failed;
}
