package moe.yumeyuka.markdown.core

/** Deliberately rejects unsupported statements rather than drawing a partial diagram. */
data class MermaidDiagram(val direction: Direction, val nodes: List<Node>, val edges: List<Edge>) {
    enum class Direction {
        LR,
        RL,
        TD,
        BT,
        SEQUENCE,
    }

    enum class Shape {
        BOX,
        ROUND,
        CIRCLE,
        DECISION,
    }

    data class Node(val id: String, val label: String, val shape: Shape, val rank: Int)

    data class Edge(
        val from: String,
        val to: String,
        val label: String,
        val dashed: Boolean,
        val arrow: Boolean,
        val thick: Boolean = false,
    )
}

private val graphHeader = Regex("(?:graph|flowchart)\\s+(LR|RL|TD|TB|BT)")
private const val ID = """[\p{L}\p{N}_]+(?:-[\p{L}\p{N}_]+)*+"""
private val graphNode =
    Regex(
        """($ID)(?:\(\(([^()]+)\)\)|\(\[([^\[\]]+)\]\)|\[("[^"]+"|[^\[\]]+)\]|\(("[^"]+"|[^()]+)\)|\{("[^"]+"|[^{}]+)\})?""",
    )
private val graphArrow = Regex("""(-->|---|-\.->|==>|===)\s*(?:\|([^|]+)\|)?|--\s+([^>]+?)\s+-->""")
private val lineBreak = Regex("<br\\s*/?>", RegexOption.IGNORE_CASE)

private fun String.label() = trim().removeSurrounding("\"").replace(lineBreak, "\n")

private val participant = Regex("participant\\s+($ID)(?:\\s+as\\s+(.+))?")
private val message = Regex("($ID)\\s*(--?>>)\\s*($ID)\\s*:\\s*(.+)")

fun parseMermaidDiagram(source: String): MermaidDiagram? {
    if (source.length > 8192) return null
    val lines =
        source
            .lineSequence()
            .filterNot { it.trimStart().startsWith("%%") }
            .flatMap { it.splitToSequence(';') }
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toList()
    val header = lines.firstOrNull() ?: return null
    val direction =
        if (header == "sequenceDiagram") MermaidDiagram.Direction.SEQUENCE
        else {
            val code = graphHeader.matchEntire(header)?.groupValues?.get(1) ?: return null
            MermaidDiagram.Direction.valueOf(if (code == "TB") "TD" else code)
        }
    val nodes = linkedMapOf<String, MermaidDiagram.Node>()
    val edges = mutableListOf<MermaidDiagram.Edge>()
    fun add(
        id: String,
        label: String = "",
        shape: MermaidDiagram.Shape = MermaidDiagram.Shape.BOX,
    ) {
        if (id !in nodes || label.isNotEmpty())
            nodes[id] = MermaidDiagram.Node(id, label.ifEmpty { id }.label(), shape, 0)
    }
    for (line in lines.drop(1)) {
        if (direction == MermaidDiagram.Direction.SEQUENCE) {
            val declaration = participant.matchEntire(line)
            if (declaration != null) {
                add(declaration.groupValues[1], declaration.groupValues[2])
                if (nodes.size > 32) return null
                continue
            }
            val (from, type, to, label) = message.matchEntire(line)?.destructured ?: return null
            if (from == to) return null
            add(from)
            add(to)
            edges += MermaidDiagram.Edge(from, to, label, type.startsWith("--"), true)
        } else {
            var rest = line
            fun takeNode(): String? {
                val (id, circle, stadium, box, round, decision) =
                    graphNode.matchAt(rest, 0)?.let {
                        rest = rest.drop(it.value.length).trimStart()
                        it.destructured
                    } ?: return null
                if (id in setOf("end", "subgraph", "style", "click", "classDef", "direction"))
                    return null
                val shape =
                    when {
                        circle.isNotEmpty() -> MermaidDiagram.Shape.CIRCLE
                        round.isNotEmpty() || stadium.isNotEmpty() -> MermaidDiagram.Shape.ROUND
                        decision.isNotEmpty() -> MermaidDiagram.Shape.DECISION
                        else -> MermaidDiagram.Shape.BOX
                    }
                add(id, circle + stadium + box + round + decision, shape)
                if (nodes.size > 32) return null
                return id
            }
            fun takeNodes(): List<String>? {
                val ids = mutableListOf(takeNode() ?: return null)
                while (rest.startsWith('&')) {
                    rest = rest.drop(1).trimStart()
                    ids += takeNode() ?: return null
                    if (ids.size > 32) return null
                }
                return ids
            }
            var from = takeNodes() ?: return null
            while (rest.isNotEmpty()) {
                val arrow = graphArrow.matchAt(rest, 0) ?: return null
                val (type, label, alternate) = arrow.destructured
                rest = rest.drop(arrow.value.length).trimStart()
                val to = takeNodes() ?: return null
                if (edges.size + from.size * to.size > 48) return null
                for (a in from) for (b in to) edges +=
                    MermaidDiagram.Edge(
                        a,
                        b,
                        (label + alternate).label(),
                        type == "-.->",
                        type != "---" && type != "===",
                        type.startsWith("=="),
                    )
                from = to
            }
        }
        if (nodes.size > 32 || edges.size > 48) return null
    }
    if (
        nodes.isEmpty() ||
            nodes.values.any { it.label.length > 80 } ||
            edges.any { it.label.length > 100 }
    )
        return null
    if (direction != MermaidDiagram.Direction.SEQUENCE) {
        // Exclude DFS back edges only from ranking. They still render around the outer margin.
        val outgoing = edges.groupBy { it.from }
        val visited = mutableSetOf<String>()
        val stack = mutableSetOf<String>()
        val forward = mutableListOf<MermaidDiagram.Edge>()
        fun visit(id: String) {
            if (!visited.add(id)) return
            stack.add(id)
            for (edge in outgoing[id].orEmpty()) {
                if (edge.to in stack) continue
                forward += edge
                visit(edge.to)
            }
            stack.remove(id)
        }
        nodes.keys.forEach(::visit)
        repeat(nodes.size) {
            for (edge in forward) {
                val target = nodes.getValue(edge.to)
                val rank = nodes.getValue(edge.from).rank + 1
                if (rank >= nodes.size) return null
                if (rank > target.rank) nodes[edge.to] = target.copy(rank = rank)
            }
        }
    }
    return MermaidDiagram(direction, nodes.values.toList(), edges)
}
