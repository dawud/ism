/* The wrapper returns the rejection status. Keep the error hook free of I/O and allocations. */
void DNSProtocolEverParseError(const char *structure, const char *field, const char *reason)
{
  (void)structure;
  (void)field;
  (void)reason;
}
