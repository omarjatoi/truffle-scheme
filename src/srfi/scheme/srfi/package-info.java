/**
 * The SRFIs (design.md D21): {@code <name>.sld} resources, one per library, named by the library's
 * canonical name with its parts joined by dots ({@code (srfi 1)} is {@code srfi.1.sld},
 * {@code (srfi 160 u8)} is {@code srfi.160.u8.sld}), each SRFI's included code in a directory of
 * its own ({@code 1/}), and the name table, {@code names.scm}, by which {@code Libraries} rewrites
 * every alias of a SRFI to its canonical name. Each is read on a SRFI's first import, never in the
 * prelude image.
 */
package scheme.srfi;
