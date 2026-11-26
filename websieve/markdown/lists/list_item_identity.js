function listBylineThumbnailReferences(item, before) {
  return (item.sourceOwnedBylineThumbnailLinks || []).filter(function(link) {
    var preceding = !!(link.compareDocumentPosition(item.sourceNode) & Node.DOCUMENT_POSITION_FOLLOWING);
    return preceding === before;
  }).map(function(link) {
    var url = materializedHttpUrl(link.getAttribute("href"));
    var label = inlineLinkLabel(link) || normalizeText(link.getAttribute("title")) || url;
    return markdownLink(label, url);
  });
}

function listItemMaterialIdentity(item, rawHref) {
  return JSON.stringify([
    item.url || "unlinked:" + (rawHref || ""),
    normalizeText(item.text || ""),
    normalizeText(item.detail || "")
  ]);
}

function listItemNamedTarget(item) {
  var source = item.sourceNode;
  var card = item.card;
  if (!source || source.nodeName !== "A" || !card || !card.contains(source)) return "";
  var destination = materializedHttpUrl(source.getAttribute("href"));
  if (!destination || destination !== materializedHttpUrl(item.url || "")) return "";
  return markdownNamedAnchorTargetHtml(source);
}
