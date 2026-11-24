import QtQuick
import qs.Commons
import "../../denon.bar/panels" as Kit

// The frosted panel host from the denon.bar plugin (hover to preview, click
// to keep). Only loaded when that plugin is installed; same API as StockHost.
Kit.PopupPanel {
  id: host
  property var softly: null
  readonly property Item slot: slotItem
  function commitHover(owner) { return Kit.PanelMotion.commitHover(owner) }

  owner: softly
  open: softly ? softly.opened : false
  focusTarget: softly ? softly.keyboardItem : null
  // Compact card by the bar, or the wide window centred on the bar (E).
  centerOnBar: softly ? softly.expanded : false
  // The Solid Glass quick card (GlassCard.qml) is 326 wide, as in Paper T1.
  contentWidth: host.fittedContentWidth(softly && softly.cardMode ? 326 : Style.space(softly && softly.expanded ? 1020 : 420))
  contentHeight: softly && softly.expanded ? host.fittedContentHeight(Style.space(740), Style.space(740))
                                           : host.fittedContentHeight(softly ? softly.contentImplicitHeight : 0, Style.space(860))

  Item { id: slotItem; anchors.fill: parent }
}
