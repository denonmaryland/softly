import QtQuick
import qs.Ui
import qs.Commons

// Omarchy's stock popup card. Softly reparents its content into `slot`.
KeyboardPanel {
  id: host
  property var softly: null
  readonly property Item slot: slotItem
  function commitHover(owner) { return false }

  owner: softly
  open: softly ? softly.opened : false
  focusTarget: softly ? softly.keyboardItem : null
  padding: Style.space(12)
  // Compact card by the bar, or the wide window centred on the bar (E).
  centerOnBar: softly ? softly.expanded : false
  contentWidth: host.fittedContentWidth(Style.space(softly && softly.expanded ? 1020 : 420))
  contentHeight: softly && softly.expanded ? host.fittedContentHeight(Style.space(740), Style.space(740))
                                           : host.fittedContentHeight(softly ? softly.contentImplicitHeight : 0, Style.space(860))

  Item { id: slotItem; anchors.fill: parent; clip: true }
}
