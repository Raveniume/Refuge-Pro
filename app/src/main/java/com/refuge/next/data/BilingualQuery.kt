package com.refuge.next.data

internal class BilingualQuery(text: String) {
    private val words = text.lowercase(java.util.Locale.ROOT).replace(Regex("[\u3400-\u9fff]+")) { " ${it.value} " }.trim().split(Regex("\\s+")).filter(String::isNotEmpty)
    // SCM accepts a single literal keyword. For mixed-language queries, a
    // model code such as P4 is a more selective anchor than a term like Rifle.
    val serviceKeyword: String? get() {
        val foreign = words.filter { word -> word.any { it in 'a'..'z' || it.isDigit() } }
        if (foreign.isEmpty() || words.none { word -> word.any { it.code in 0x3400..0x9fff } }) return null
        return foreign.maxWithOrNull(compareBy<String> { word -> word.any(Char::isDigit) }.thenBy { it.length })
    }
    val empty: Boolean get() = words.isEmpty()

    fun matches(fields: Iterable<String?>): Boolean {
        if (words.isEmpty()) return true
        val searchable = fields.filterNotNull().joinToString("\n").lowercase(java.util.Locale.ROOT)
        return words.all(searchable::contains)
    }
}
