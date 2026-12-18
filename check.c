#define _POSIX_C_SOURCE 200809L
#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>
#include <jansson.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static size_t row;

static void fail(const char *reason) {
    fprintf(stderr, "row %zu: %s\n", row, reason);
    exit(2);
}

static pcre2_code *compile(const char *mode) {
    FILE *file = fopen("email.regex", "rb");
    char *source = NULL;
    size_t size = 0;
    if (!file) fail("missing regex");
    ssize_t len = getdelim(&source, &size, '\0', file);
    if (len <= 0 || !feof(file)) fail("invalid regex file");
    fclose(file);
    if (strcmp(mode, "addr")) {
        char marker[32];
        int n = snprintf(marker, sizeof marker, "(?<%s>){0}", mode);
        char *flag = strstr(source, marker);
        if (!flag) fail("missing profile");
        flag[n-2] = '1';
    }
    int error;
    PCRE2_SIZE at;
    pcre2_code *re = pcre2_compile((PCRE2_SPTR)source, len,
        PCRE2_EXTENDED | PCRE2_UTF, &error, &at, NULL);
    free(source);
    if (!re) {
        PCRE2_UCHAR message[256];
        pcre2_get_error_message(error, message, sizeof message);
        fprintf(stderr, "regex byte %zu: %s\n", at, message);
        exit(2);
    }
    return re;
}

static int check(char *line) {
    static const char *modes[] = {"addr", "mailbox", "legacy", "app", NULL};
    static const char *names[] = {"local_part", "domain", "display_name"};
    static pcre2_code *patterns[sizeof modes / sizeof *modes];
    if ((*line != '+' && *line != '-') || line[1] != '\t') fail("invalid sign");
    char *mode = line + 2, *field = strchr(mode, '\t');
    if (!field) fail("missing input");
    *field++ = 0;
    int index = 0;
    while (modes[index] && strcmp(mode, modes[index])) ++index;
    if (!modes[index]) fail("unknown profile");
    if (!patterns[index]) patterns[index] = compile(mode);
    pcre2_code *re = patterns[index];

    json_t *values[4];
    int n = 0;
    while (field) {
        char *next = strchr(field, '\t');
        if (next) *next++ = 0;
        if (n == 4) fail("extra field");
        size_t len = strlen(field);
        if (n == 3 && !strcmp(field, "null")) values[n] = json_null();
        else {
            if (!len || field[0] != '"' || field[len-1] != '"') fail("expected string");
            values[n] = json_loadb(field, len, JSON_DECODE_ANY | JSON_ALLOW_NUL, NULL);
            if (!json_is_string(values[n])) fail("invalid JSON string");
        }
        ++n;
        field = next;
    }
    if (n != 1 && (n != 4 || *line != '+')) fail("invalid captures");

    PCRE2_SPTR input = (PCRE2_SPTR)json_string_value(values[0]);
    pcre2_match_data *match = pcre2_match_data_create_from_pattern(re, NULL);
    if (!match) fail("allocation failed");
    int rc = pcre2_match(re, input, json_string_length(values[0]), 0, 0, match, NULL);
    if (rc < 0 && rc != PCRE2_ERROR_NOMATCH) {
        fprintf(stderr, "PCRE2 error %d\n", rc);
        fail("match failed");
    }
    int ok = (rc >= 0) == (*line == '+');
    for (int i = 1; ok && i < n; ++i) {
        int group = pcre2_substring_number_from_name(re, (PCRE2_SPTR)names[i-1]);
        if (group <= 0) fail("missing capture");
        PCRE2_SIZE *span = pcre2_get_ovector_pointer(match) + 2*group;
        ok = span[0] == PCRE2_UNSET ? json_is_null(values[i]) :
            json_is_string(values[i]) && span[1]-span[0] == json_string_length(values[i]) &&
            !memcmp(input + span[0], json_string_value(values[i]), span[1]-span[0]);
    }
    if (ok && n == 4) {
        PCRE2_SIZE *offset = pcre2_get_ovector_pointer(match);
        int address = pcre2_substring_number_from_name(re, (PCRE2_SPTR)"addr_spec");
        int local = pcre2_substring_number_from_name(re, (PCRE2_SPTR)"local_part");
        int domain = pcre2_substring_number_from_name(re, (PCRE2_SPTR)"domain");
        ok = address > 0 && local > 0 && domain > 0 &&
             offset[2*address] == offset[2*local] &&
             offset[2*address+1] == offset[2*domain+1];
    }
    pcre2_match_data_free(match);
    for (int i = 0; i < n; ++i) json_decref(values[i]);
    return ok;
}

int main(void) {
    char *line = NULL;
    size_t size = 0;
    ssize_t len;
    int failed = 0;
    while ((len = getline(&line, &size, stdin)) != -1) {
        ++row;
        if (memchr(line, 0, len)) fail("raw NUL");
        if (line[len-1] == '\n') {
            line[--len] = 0;
            if (len && line[len-1] == '\r') line[--len] = 0;
        }
        int ok = check(line);
        printf("%s %zu\n", ok ? "ok" : "FAIL", row);
        failed |= !ok;
    }
    free(line);
    if (!row || !feof(stdin)) fail("empty or unreadable corpus");
    return failed;
}
