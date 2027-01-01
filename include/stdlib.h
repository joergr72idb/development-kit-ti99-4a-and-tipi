/* libti99ALL has no stdlib.h. There is no heap and no exit(): a program ends when main returns. */
#ifndef STDLIB_H
#define STDLIB_H
#include <stddef.h>
int atoi(char *s);                      /* libti99ALL's, also in its string.h */
#endif
