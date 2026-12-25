package moe.yumeyuka.markdown.core

/** A bounded subset of TeX, without macro expansion, file access or executable commands. */
sealed interface MathExpression {
    data class Text(val value: String) : MathExpression

    data class Row(val items: List<MathExpression>) : MathExpression

    data class Fraction(val top: MathExpression, val bottom: MathExpression) : MathExpression

    data class Root(val body: MathExpression, val degree: MathExpression? = null) : MathExpression

    data class Delimited(val left: String, val body: MathExpression, val right: String) :
        MathExpression

    data class Grid(val rows: List<List<MathExpression>>, val environment: String) : MathExpression

    data class Operator(val value: String) : MathExpression

    data class Scripts(
        val base: MathExpression,
        val upper: MathExpression?,
        val lower: MathExpression?,
    ) : MathExpression
}

fun parseMathExpression(source: String): MathExpression? {
    if (source.isBlank() || source.length > 1024) return null
    return try {
        MathReader(source).row(0)
    } catch (_: IllegalArgumentException) {
        null
    }
}

private val symbols =
    mapOf(
        "alpha" to "α",
        "beta" to "β",
        "gamma" to "γ",
        "delta" to "δ",
        "epsilon" to "ϵ",
        "varepsilon" to "ε",
        "zeta" to "ζ",
        "eta" to "η",
        "theta" to "θ",
        "iota" to "ι",
        "kappa" to "κ",
        "lambda" to "λ",
        "mu" to "μ",
        "nu" to "ν",
        "xi" to "ξ",
        "pi" to "π",
        "rho" to "ρ",
        "sigma" to "σ",
        "tau" to "τ",
        "upsilon" to "υ",
        "phi" to "ϕ",
        "varphi" to "φ",
        "chi" to "χ",
        "psi" to "ψ",
        "omega" to "ω",
        "Delta" to "Δ",
        "Gamma" to "Γ",
        "Theta" to "Θ",
        "Sigma" to "Σ",
        "Omega" to "Ω",
        "Lambda" to "Λ",
        "Phi" to "Φ",
        "Psi" to "Ψ",
        "Pi" to "Π",
        "infty" to "∞",
        "pm" to "±",
        "times" to "×",
        "div" to "÷",
        "cdot" to "·",
        "ldots" to "…",
        "cdots" to "⋯",
        "dots" to "…",
        "vdots" to "⋮",
        "ddots" to "⋱",
        "ast" to "∗",
        "circ" to "∘",
        "otimes" to "⊗",
        "oplus" to "⊕",
        "mp" to "∓",
        "lt" to "<",
        "gt" to ">",
        "ne" to "≠",
        "sim" to "∼",
        "propto" to "∝",
        "ll" to "≪",
        "gg" to "≫",
        "leftarrow" to "←",
        "leftrightarrow" to "↔",
        "Leftrightarrow" to "⇔",
        "mapsto" to "↦",
        "iff" to "⇔",
        "implies" to "⇒",
        "cup" to "∪",
        "cap" to "∩",
        "subset" to "⊂",
        "subseteq" to "⊆",
        "supset" to "⊃",
        "supseteq" to "⊇",
        "emptyset" to "∅",
        "setminus" to "∖",
        "land" to "∧",
        "lor" to "∨",
        "neg" to "¬",
        "mid" to "∣",
        "langle" to "⟨",
        "rangle" to "⟩",
        "vert" to "|",
        "Vert" to "‖",
        "|" to "‖",
        "le" to "≤",
        "leq" to "≤",
        "ge" to "≥",
        "geq" to "≥",
        "neq" to "≠",
        "approx" to "≈",
        "equiv" to "≡",
        "to" to "→",
        "rightarrow" to "→",
        "Rightarrow" to "⇒",
        "in" to "∈",
        "notin" to "∉",
        "forall" to "∀",
        "exists" to "∃",
        "int" to "∫",
        "iint" to "∬",
        "oint" to "∮",
        "partial" to "∂",
        "nabla" to "∇",
        "sin" to "sin",
        "cos" to "cos",
        "tan" to "tan",
        "cot" to "cot",
        "arcsin" to "arcsin",
        "arccos" to "arccos",
        "arctan" to "arctan",
        "det" to "det",
        "log" to "log",
        "ln" to "ln",
        "exp" to "exp",
        "quad" to "\u2003",
        "qquad" to "\u2003\u2003",
        ";" to "\u2005",
        ":" to "\u2005",
        "," to "\u2009",
        " " to " ",
        "{" to "{",
        "}" to "}",
        "%" to "%",
        "&" to "&",
        "$" to "$",
        "_" to "_",
    )

private val blackboard =
    mapOf("R" to "ℝ", "N" to "ℕ", "Q" to "ℚ", "Z" to "ℤ", "C" to "ℂ", "P" to "ℙ")

private class MathReader(val input: String) {
    var index = 0
    var atoms = 0

    fun peek(): Char? {
        while (input.getOrNull(index)?.isWhitespace() == true) index++
        return input.getOrNull(index)
    }

    fun row(depth: Int, vararg stops: String): MathExpression {
        val terms = mutableListOf<MathExpression>()
        while (
            peek() != null &&
                peek() != '}' &&
                stops.none {
                    input.startsWith(it, index) &&
                        (it != "\\right" || input.getOrNull(index + it.length)?.isLetter() != true)
                }
        ) {
            val base = atom(depth)
            var upper: MathExpression? = null
            var lower: MathExpression? = null
            while (peek() == '^' || peek() == '_') {
                if (input[index++] == '^') {
                    require(upper == null)
                    upper = atom(depth + 1)
                } else {
                    require(lower == null)
                    lower = atom(depth + 1)
                }
            }
            val term =
                if (upper == null && lower == null) base
                else MathExpression.Scripts(base, upper, lower)
            val previous = terms.lastOrNull()
            if (previous is MathExpression.Text && term is MathExpression.Text) {
                terms[terms.lastIndex] = MathExpression.Text(previous.value + term.value)
            } else terms += term
        }
        require(terms.isNotEmpty() && (depth > 0 || index == input.length))
        return terms.singleOrNull() ?: MathExpression.Row(terms)
    }

    private fun consume(token: String): Boolean {
        peek()
        if (!input.startsWith(token, index)) return false
        index += token.length
        return true
    }

    private fun literal(): String {
        require(consume("{"))
        val end = input.indexOf('}', index)
        require(end > index)
        val text = input.substring(index, end)
        require(text.none { it in "{\\^_" })
        index = end + 1
        return text
    }

    private fun delimiter(): String {
        val ch = requireNotNull(peek())
        index++
        if (ch == '.') return ""
        if (ch == '\\') {
            val start = index
            while (input.getOrNull(index)?.isLetter() == true) index++
            if (index == start && index < input.length) index++
            return when (input.substring(start, index)) {
                "{",
                "lbrace" -> "{"
                "}",
                "rbrace" -> "}"
                "langle" -> "⟨"
                "rangle" -> "⟩"
                "vert",
                "lvert",
                "rvert" -> "|"
                "|",
                "Vert",
                "lVert",
                "rVert" -> "‖"
                else -> throw IllegalArgumentException()
            }
        }
        require(ch in "()[]|")
        return ch.toString()
    }

    private fun grid(depth: Int): MathExpression {
        val name = literal()
        val (left, right) =
            when (name) {
                "matrix",
                "aligned" -> "" to ""
                "pmatrix" -> "(" to ")"
                "bmatrix" -> "[" to "]"
                "vmatrix" -> "|" to "|"
                "Vmatrix" -> "‖" to "‖"
                "cases" -> "{" to ""
                else -> throw IllegalArgumentException()
            }
        val rows = mutableListOf<List<MathExpression>>()
        val end = "\\end{$name}"
        do {
            val cells = mutableListOf<MathExpression>()
            do {
                cells += row(depth, "&", "\\\\", end)
            } while (consume("&"))
            require(rows.isEmpty() || cells.size == rows.first().size)
            rows += cells
            if (!consume("\\\\")) break
            peek()
        } while (!input.startsWith(end, index))
        require(consume(end))
        val grid = MathExpression.Grid(rows, name)
        return if (left.isEmpty()) grid else MathExpression.Delimited(left, grid, right)
    }

    private fun atom(depth: Int): MathExpression {
        require(depth <= 16 && ++atoms <= 256)
        val ch = requireNotNull(peek())
        index++
        require(ch !in "}^_&%$#~" && !ch.isSurrogate())
        if (ch == '{') {
            val body = row(depth + 1)
            require(peek() == '}')
            index++
            return body
        }
        if (ch != '\\') return MathExpression.Text(if (ch == '-') "−" else ch.toString())
        val start = index
        require(index < input.length)
        while (input.getOrNull(index)?.isLetter() == true) index++
        if (index == start) index++
        return when (val command = input.substring(start, index)) {
            "frac",
            "dfrac",
            "tfrac" -> MathExpression.Fraction(atom(depth + 1), atom(depth + 1))
            "sqrt" -> {
                val degree =
                    if (consume("[")) row(depth + 1, "]").also { require(consume("]")) } else null
                MathExpression.Root(atom(depth + 1), degree)
            }
            "left" -> {
                val left = delimiter()
                val body = row(depth + 1, "\\right")
                require(consume("\\right"))
                MathExpression.Delimited(left, body, delimiter())
            }
            "begin" -> grid(depth + 1)
            "sum" -> MathExpression.Operator("∑")
            "prod" -> MathExpression.Operator("∏")
            "bigcup" -> MathExpression.Operator("⋃")
            "bigcap" -> MathExpression.Operator("⋂")
            "lim",
            "max",
            "min",
            "sup",
            "inf" -> MathExpression.Operator(command)
            "mathbb" -> MathExpression.Text(requireNotNull(blackboard[literal()]))
            "text",
            "operatorname",
            "mathrm" -> MathExpression.Text(literal())
            else -> MathExpression.Text(requireNotNull(symbols[command]))
        }
    }
}
