/* not in libti99ALL; the setup puts it into the library */
char *strcat(char *d, const char *s)
{
    char *p = d;

    while (*p)
        ++p;
    while ((*p++ = *s++) != 0)
        ;
    return d;
}
