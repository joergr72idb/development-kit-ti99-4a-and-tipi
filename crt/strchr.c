/* not in libti99ALL; the setup puts it into the library */
char *strchr(const char *s, int c)
{
    for (; *s != (char)c; ++s)
        if (!*s)
            return 0;
    return (char *)s;
}
