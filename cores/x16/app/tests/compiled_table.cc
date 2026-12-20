// The application's real core table under another name, for tests that need the compiled-in descriptors next to a table of their own (test_descgen: the record's core is
// compared with the compiled-in descriptor of the same core, while the start must not find that one).
// the Commander X16's app is its own build (run.sh x16app): its table is its core only
#include "cores.h"
extern const CoreDesc x16_desc;              // cores.h lists the shared app's cores; the Commander X16 is its own app (cores/x16/app/lib)
extern const CoreDesc *const compiled_in_table[];   // a const array at namespace scope is internal unless declared extern: test_descgen.cc links it
const CoreDesc *const compiled_in_table[] = { &x16_desc, 0 };
