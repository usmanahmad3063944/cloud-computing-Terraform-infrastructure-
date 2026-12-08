import { z } from "zod";

// Zod can generate code at run time to go faster. Our Content-Security-Policy forbids that
// (it would also allow injected code), so tell Zod not to try.
z.config({ jitless: true });
