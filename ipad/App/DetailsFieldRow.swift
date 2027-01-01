import FrontBellCore

/// One row of the details form: one field, or two beside each other.
struct DetailsFieldRow: Identifiable {
    let fields: [DetailsForm.Field]

    var id: DetailsForm.Field { fields[0] }

    /// Every field on its own row, in the order the form gives. `paired` puts Name and Phone
    /// beside each other when both are asked.
    static func rows(for fields: [DetailsForm.Field], paired: Bool) -> [DetailsFieldRow] {
        guard paired, fields.contains(.name), fields.contains(.phone) else {
            return fields.map { DetailsFieldRow(fields: [$0]) }
        }
        let rest = fields.filter { $0 != .name && $0 != .phone }
        return [DetailsFieldRow(fields: [.name, .phone])] + rest.map { DetailsFieldRow(fields: [$0]) }
    }
}
