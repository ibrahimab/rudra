# rudra_host

Host composition owns the SDK instrumentation and the native execution
lifetime. Scan admission creates independent measurement sources and, only
on authorized demand, a private capture per execution. Replacing the slot
does not transfer old pending data. Session release revokes access and
retires its capture while native cancellation and cleanup follow the
existing owner checks.

Shutdown drains native execution and owned measurement sources. Retiring
instrumentation closes event admission. Independently attached event or
debug handlers can still be finishing. A trusted owner needing completion
can await its handle or `instrumentation.events.done` outside the callback.
No transient record substitutes for a journal commit, revalidation or
confirmation. See [ADR 0010](../../docs/decisions/0010-typed-publication-and-observation.md).
