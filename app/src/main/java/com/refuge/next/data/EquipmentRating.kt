package com.refuge.next.data

import org.json.JSONObject

/** Equipment class and grade are separate fields, independent of maker and size. */
internal enum class EquipmentClass(val zh: String, val short: String, val en: String) {
    Military("军用", "军", "Mil"),
    Civilian("民用", "民", "Civil"),
    Industrial("工业", "工", "Ind"),
    Stealth("隐形", "隐", "Stealth"),
    Competition("竞速", "竞", "Comp");

    companion object {
        fun from(raw: String?): EquipmentClass? = entries.firstOrNull {
            it.name.equals(raw,true) || it.zh == raw || it.short == raw || it.en.equals(raw,true)
        }
    }
}

internal data class EquipmentRating(val kind: EquipmentClass, val grade: String) {
    fun label(english: Boolean) = (if (english) kind.en else kind.short) + " " + grade
    val terms: String get() = "${label(false)} ${label(true)} ${kind.zh} $grade ${kind.name} $grade"

    companion object {
        fun read(part: JSONObject?, wiki: TerminalItem? = null): EquipmentRating? {
            val kind = EquipmentClass.from(part?.optJSONObject("i18n")?.optString("class"))
                ?: EquipmentClass.from(wiki?.facetValue("类别")) ?: return null
            val grade = ((part?.opt("grade") as? String) ?: wiki?.facetValue("等级"))?.trim()?.uppercase()
            if (grade == null || grade.length != 1 || grade[0] !in 'A'..'D') return null
            return EquipmentRating(kind, grade)
        }
    }
}

// Treat "mil A" as a single filter, so an A in a manufacturer's name cannot
// satisfy the grade of an otherwise matching B or C component.
internal class RatingQuery(text: String) {
    private val match = ratingTerm.find(text)
    val rating = match?.let { m -> EquipmentClass.from(m.groupValues[1])?.let {
        EquipmentRating(it,m.groupValues[2].uppercase())
    } }
    val remainder = if (match == null) text else text.removeRange(match.range)
    val words = BilingualQuery(remainder)

    companion object {
        private val ratingTerm = Regex(
            """(?<![a-z0-9])(军用?|民用?|工业?|隐形?|竞速?|mil(?:itary)?|civil(?:ian)?|ind(?:ustrial)?|stealth|comp(?:etition)?)\s*([a-d])(?![a-z0-9])""",
            RegexOption.IGNORE_CASE)
    }
}
