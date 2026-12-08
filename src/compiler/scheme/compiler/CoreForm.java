package scheme.compiler;

/**
 * The core forms (design.md D3). (r7rs %primitives) exports each under its name, and the standard
 * libraries re-export them (D15); in the interaction environment an unbound identifier with a core
 * form's name is that core form.
 *
 * <p>The auxiliary syntax of R7RS §4.2 and §4.3.2 ({@code else}, {@code =>}, {@code ...},
 * {@code _}) is bound here too, as keywords that are an error anywhere but where a macro looks for
 * them: a syntax-rules literal matches them by binding, and {@code ...} and {@code _} in patterns
 * are recognized by name. Without a binding, a library that exports them would export a variable
 * nothing defines (design.md D18).
 *
 * <p>SRFI 139's {@code define-syntax-parameter} and {@code syntax-parameterize} (design.md D3,
 * "Syntax parameters") are core forms too, named as a SRFI's primitives are (D21,
 * {@code %srfi-139-syntax-parameterize}) and renamed by {@code (srfi 139)}'s export, so the
 * interaction environment, which imports (r7rs %primitives), has them only through an import. So
 * are SRFI 188's splicing forms, 212's {@code alias}, 206's {@code define-auxiliary-syntax}, and
 * 147's {@code define-syntax}, {@code let-syntax} and {@code letrec-syntax}, whose transformer spec
 * may be a keyword or a macro use (design.md D3).
 *
 * <p>R7RS's auxiliary syntax, and {@code unquote} and {@code unquote-splicing}, is SRFI 206's
 * auxiliary syntax of its name ({@link #isAuxiliary}): a syntax parameter whose default is the
 * syntax error (D3, "Auxiliary syntax keywords").
 */
enum CoreForm {
    QUOTE("quote"),
    QUASIQUOTE("quasiquote"),
    UNQUOTE("unquote"),
    UNQUOTE_SPLICING("unquote-splicing"),
    LAMBDA("lambda"),
    IF("if"),
    SET("set!"),
    DEFINE("define"),
    BEGIN("begin"),
    LETREC_STAR("letrec*"),
    DEFINE_SYNTAX("define-syntax"),
    LET_SYNTAX("let-syntax"),
    LETREC_SYNTAX("letrec-syntax"),
    SYNTAX_RULES("syntax-rules"),
    INCLUDE("include"),
    INCLUDE_CI("include-ci"),
    COND_EXPAND("cond-expand"),
    DEFINE_LIBRARY("define-library"),
    IMPORT("import"),
    SYNTAX_ERROR("syntax-error"),
    PROMPT("%prompt"),
    ELSE("else"),
    ARROW("=>"),
    ELLIPSIS("..."),
    UNDERSCORE("_"),
    DEFINE_SYNTAX_PARAMETER("%srfi-139-define-syntax-parameter", "define-syntax-parameter"),
    SYNTAX_PARAMETERIZE("%srfi-139-syntax-parameterize", "syntax-parameterize"),
    SPLICING_LET_SYNTAX("%srfi-188-splicing-let-syntax", "splicing-let-syntax"),
    SPLICING_LETREC_SYNTAX("%srfi-188-splicing-letrec-syntax", "splicing-letrec-syntax"),
    ALIAS("%srfi-212-alias", "alias"),
    DEFINE_AUXILIARY_SYNTAX("%srfi-206-define-auxiliary-syntax", "define-auxiliary-syntax"),
    CUSTOM_DEFINE_SYNTAX("%srfi-147-define-syntax", "define-syntax"),
    CUSTOM_LET_SYNTAX("%srfi-147-let-syntax", "let-syntax"),
    CUSTOM_LETREC_SYNTAX("%srfi-147-letrec-syntax", "letrec-syntax");

    /** The name (r7rs %primitives) exports it under, which the interaction environment finds it by. */
    final String keyword;
    /** The name its syntax errors give it: its keyword, or the SRFI's name for a SRFI's form. */
    final String shown;

    CoreForm(String keyword) {
        this(keyword, keyword);
    }

    CoreForm(String keyword, String shown) {
        this.keyword = keyword;
        this.shown = shown;
    }

    /**
     * Whether this is R7RS's auxiliary syntax, which SRFI 206 makes the auxiliary syntax of its
     * name: {@code else}, {@code =>}, {@code ...}, {@code _}, {@code unquote},
     * {@code unquote-splicing}.
     */
    boolean isAuxiliary() {
        return this == ELSE || this == ARROW || this == ELLIPSIS || this == UNDERSCORE || this == UNQUOTE || this == UNQUOTE_SPLICING;
    }

    /** The core form that is R7RS's auxiliary syntax of this name, or null. */
    static CoreForm auxiliary(String name) {
        for (CoreForm form : values()) {
            if (form.isAuxiliary() && form.keyword.equals(name)) {
                return form;
            }
        }
        return null;
    }
}
