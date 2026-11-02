# Business profile review

Small extension of Margaret's established native settings design; no visual direction redraw. SwiftUI uses MargaretTheme and MargaretComponents. The web inspector cannot inspect native views; local simulator renders and XCTest journeys provide evidence instead.

The screen answers: which business details will customers see on new documents? A single scrollable column contains the legal name, address, display email, phone, VAT registration and default rate, payment instructions, and default terms. Previously saved combined contact text stays editable rather than being guessed apart. The display email is distinct from the authentication email. Default terms are visible in each new draft before commercial approval.

The owner edits a versioned, business-scoped profile. Typical data is one address, one email, one phone, a VAT number and percentage, several lines of bank instructions and a short terms paragraph. The fixture uses Birch Garden Works, sample account details and example.test email addresses. These are test data only.

The established face remains flat surfaces, system sans, neutral navigation, persistent labels, 24-point margins, large touch targets and a single bottom Save business details action. Group headings separate contact, VAT and payment/terms without new cards. Done dismisses the keyboard; Save reappears once editing focus ends. Errors sit beside Save. Loading uses the reserved header slot.

Final visual review covers light and dark appearances, regular and maximum accessibility text, the lower payment/terms section, failed loading, disabled owner actions and keyboard focus. Actual keyboard and Settings sheet captures are also taken in the interaction journeys.

The first review identified three changes: reduce the long introduction so an editable field appears on the first accessibility screen, shorten the accessibility Save label to one line, and replace the raw network error code with a useful retry message. All three are applied in the final images under `screenshots/`.

The screen answers its question with labelled business fields and one Save action. The fields, section headings and button share the same page edges. Navigation and surfaces remain neutral; destructive colour is confined to the existing Settings sign-out. The VAT percentage uses the existing deterministic basis-point conversion; there are no decorative charts or invented figures. Empty fields remain editable, and connection failure offers Try again. At maximum text size, the single-line legal-name input scrolls horizontally while focused; all persistent labels remain visible. No web-inspector result is claimed for SwiftUI.

Native model and visual tests passed. Both save/reopen journeys passed in selected simulator runs, including explicit field clearing, VAT entry, validation beside Save and default terms in a new draft. The final large-text and visual result bundle is `/tmp/margaret-business-controls.xcresult`. An isolated checkout avoids the concurrent voice changes in the shared workspace; its full gate and all 14 browser journeys passed. Single-line fields now have standard clear controls, with accessible labels and 44-point targets.
