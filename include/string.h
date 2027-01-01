/* libti99ALL's string.h and three functions that it does not have (crt/str*.c) */
#include_next <string.h>
#ifndef KIT_STRING_H
#define KIT_STRING_H
int strncmp(const char *a, const char *b, int n);
char *strcat(char *d, const char *s);
char *strchr(const char *s, int c);     /* 0 when it is not there */
#endif
