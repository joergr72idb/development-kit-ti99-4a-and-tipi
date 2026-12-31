/* memcpy for libti99ALL, in place of its own (tools/setup-linux.sh puts it into opt/libti99/lib/libti99.a).
 * The library's one (revision 866e3c0) leaves out the last byte when both addresses are even and the length is
 * odd (3 or more): after the words it begins at the first byte again. More: docs/libti99all-memcpy/README.md. memmove uses memcpy, too. */
void *memcpy(void *dest, const void *src, int cnt)
{
    unsigned char *d = dest;
    const unsigned char *s = src;

    if (!(((unsigned int)d | (unsigned int)s) & 1))
        for (; cnt > 1; cnt -= 2, d += 2, s += 2)
            *(unsigned int *)d = *(const unsigned int *)s;
    for (; cnt > 0; --cnt)
        *d++ = *s++;
    return dest;
}
