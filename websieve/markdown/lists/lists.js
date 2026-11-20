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

function listDetailWithoutContext(detail, contextValues) {
  var remaining = stripGenericListControlPhrases(detail || "");
  if (!remaining) return "";
  var represented = contextValues.map(normalizeText).filter(Boolean);
  return remaining.split(/\s+(?:[-|·])\s+/).filter(function(segment) {
    return represented.indexOf(normalizeText(segment)) === -1;
  }).join(" - ");
}

function listClonedCardNode(card, clone, node) {
  var path = [];
  while (node && node !== card) {
    var parent = node.parentNode;
    if (!parent) return null;
    path.unshift(Array.prototype.indexOf.call(parent.childNodes, node));
    node = parent;
  }
  if (node !== card) return null;
  return path.reduce(function(current, index) {
    return current && current.childNodes[index];
  }, clone);
}

function listTextWithReferences(node, visibilityChecked, primaryUrl, allowedLinks, primaryProseLinks) {
  if (!node || !node.cloneNode) return "";
  var linkedRoot = node.closest && node.closest("a[href]");
  var clone = visibilityChecked ? node : node.cloneNode(true);
  if (!visibilityChecked) pruneListCardVisibility(node, clone);
  pruneClosedMarkdownDisclosures(clone);
  if (clone.matches && clone.matches("a[href]")) {
    var rootLabel = normalizeText(clone.textContent || clone.getAttribute("aria-label") || "");
    var rootUrl = materializedHttpUrl(clone.getAttribute("href"));
    var samePrimary = primaryUrl && rootUrl && listCanonicalKey(rootUrl) === listCanonicalKey(primaryUrl);
    var rootImageReference = listLinkedImageReferenceMarkdown(clone, !samePrimary, node);
    if (rootImageReference) return rootImageReference;
    if (primaryUrl && rootUrl && listCanonicalKey(rootUrl) === listCanonicalKey(primaryUrl)) return rootLabel;
    var rootTarget = !samePrimary ? markdownNamedAnchorTargetHtml(node) : "";
    return rootTarget + markdownLink(rootLabel || inlineLinkLabel(clone) || normalizeText(clone.getAttribute("title")), clone.getAttribute("href"));
  }
  clone.querySelectorAll("img[src]").forEach(function(image) {
    if (linkedRoot || normalizeText(image.getAttribute("alt") || "") ||
        image.closest("a[href], pre, code, kbd, samp, button, [role='button' i], [role='tab' i], [role='menuitem' i], [role='toolbar' i], nav, [role='navigation' i]")) return;
    var url = materializedHttpUrl(image.getAttribute("src"));
    if (url) image.replaceWith(clone.ownerDocument.createTextNode(" ![](" + url + ") "));
  });
  clone.querySelectorAll("a[href]").forEach(function(link) {
    var label = normalizeText(link.textContent || link.getAttribute("aria-label") || "");
    var url = materializedHttpUrl(link.getAttribute("href"));
    var linked = (!allowedLinks || allowedLinks.has(link)) &&
      !(primaryUrl && url && listCanonicalKey(url) === listCanonicalKey(primaryUrl) &&
        !(primaryProseLinks && primaryProseLinks.has(link)));
    var imageReference = linked && listLinkedImageReferenceMarkdown(link, true, node);
    if (imageReference) {
      escapeMarkdownLinkImageBoundary(link, clone);
      link.replaceWith(clone.ownerDocument.createTextNode(imageReference));
      return;
    }
    if (linked && !label) {
      label = inlineLinkLabel(link) || normalizeText(link.getAttribute("title"));
      if (!label && emptyMarkdownSelfControl(link, url, clone)) linked = false;
      if (linked && !label) label = url || "";
    }
    if (linked && url && label) escapeMarkdownLinkImageBoundary(link, clone);
    var target = linked ? markdownNamedAnchorTargetHtml(link, clone) : "";
    link.replaceWith(clone.ownerDocument.createTextNode(linked ? target + markdownLink(label, url) : label));
  });
  return normalizeText(clone.textContent);
}

function listSupplementalInteractionLink(link) {
  if (!link || !link.matches) return false;
  var owner = link.closest("[class*='comment' i], [id*='comment' i], [class*='reply' i], [id*='reply' i]");
  var url = materializedHttpUrl(link.getAttribute("href")) || "";
  return !!owner || genericListCardDiscussionLink(link) || /\/(?:comments?|comentarios?|replies)(?:\/|$)/i.test(url);
}

function listSupplementalNavigationOwner(node) {
  var owner = node;
  while (owner) {
    if (owner.matches && owner.matches("nav, header, footer, aside")) return true;
    var roles = normalizeText(owner.getAttribute && owner.getAttribute("role") || "").toLowerCase().split(/\s+/);
    if (roles.some(function(role) { return ["navigation", "menu", "menubar"].indexOf(role) >= 0; })) return true;
    owner = owner.parentElement;
  }
  return false;
}

function listSupplementalHeadingReference(link, item, card) {
  if (!link || !item || !item.sourceNode || !card || !card.contains ||
      !card.contains(item.sourceNode)) return false;
  var heading = link.closest("h1, h2, h3, h4");
  if (!heading || !card.contains(heading) || !heading.contains(item.sourceNode) ||
      listSupplementalNavigationOwner(heading)) return false;
  var links = Array.prototype.filter.call(heading.querySelectorAll("a[href]"), function(anchor) {
    return !listCardNodeHidden(anchor);
  });
  if (links.length < 2 || links.length > 5 || links.indexOf(link) === -1 ||
      links.indexOf(item.sourceNode) === -1) return false;
  if (!links.every(function(anchor) {
    var url = materializedHttpUrl(anchor.getAttribute("href"));
    return url && new URL(url).origin === location.origin;
  })) return false;
  var clone = heading.cloneNode(true);
  clone.querySelectorAll("a[href]").forEach(function(anchor) { anchor.remove(); });
  return /^[\s»›>\/|·:;,.–—-]*$/.test(clone.textContent || "");
}

function listItemSocialFields(item) {
  item = item || {};
  var card = item.card;
  var timeSelector = "time, [datetime], [class~='time'], [class*='timestamp' i], [class*='date' i]";
  var scoreSelector = "[class*='score' i], [data-score], [data-karma]";
  var replySelector = ".reply, .replies, .comment, .comments, [class~='reply'], [class~='replies'], [class~='comment'], [class~='comments'], [class*='reply'], [class*='replie'], [class*='comment'], [data-reply], [data-replies], [data-comment], [data-comments]";
  var communitySelector = "[class*='community' i], [class*='subreddit' i], [data-community]";
  var authorNode = cardFieldNode(card, "[rel~='author'], [itemprop~='author'], [class*='author' i], [class*='byline' i], [data-author]", function(node) {
    return genericListAuthorMetadataNode(node) && !genericListInteractionOwner(node);
  });
  var owned = {
    author: cardFieldValue(authorNode, item.url, true),
    time: cardField(card, timeSelector, item.url),
    score: cardField(card, scoreSelector, item.url),
    replyCount: cardField(card, replySelector, item.url, false, function(node) {
      return !genericListAuthorMetadataNode(node);
    }),
    community: cardField(card, communitySelector, item.url)
  };
  var timeNode = card && card.querySelector ? cardOwnedNodes(card, timeSelector)[0] : null;
  return {
    authorNode: owned.author ? authorNode : null,
    timeNode: timeNode,
    scoreNode: card && card.querySelector ? cardOwnedNodes(card, scoreSelector)[0] : null,
    author: owned.author || item.author,
    time: listTimeMetadataContext(card, timeNode, owned.time || item.time),
    score: owned.score || item.score,
    replyCount: owned.replyCount || item.replyCount,
    community: owned.community || item.community,
    owned: owned
  };
}

function listOwnedCardMetadataContext(card) {
  if (!card || !card.querySelectorAll) return null;
  var owners = Array.prototype.filter.call(card.querySelectorAll("*"), function(node) {
    return (node.__fetchUtilOwnedCardMetadata || listOwnedCardMetadata(node)) &&
      closestGenericListCard(node) === card;
  }).filter(function(node, _index, all) {
    return !all.some(function(parent) { return parent !== node && parent.contains(node); });
  });
  if (!owners.length) return null;
  var values = owners.map(function(owner) {
    var clone = listRecordCloneWithTimeDeclarations(owner);
    pruneListCardVisibility(owner, clone);
    clone.querySelectorAll("nav, header, footer, aside, form, [role='navigation'], [role='menu'], [role='toolbar']").forEach(function(control) {
      control.remove();
    });
    stripUIWidgets(clone, { preserveCommentCounts: true });
    pruneClosedMarkdownDisclosures(clone);
    return listTextWithReferences(clone, true);
  }).filter(Boolean);
  return values.length ? { nodes: owners, values: values } : null;
}

function listItemContextValues(item, primaryUrls, primaryRecordKeys, readTableHeaders) {
  if (item.groupLabel != null) return item.groupLabel ? [item.groupLabel] : [];
  if (!listItemOwnsCardContext(item, primaryRecordKeys)) return [];
  if (item.sourceOwnedLegacyPeerContext) return item.detail ? [item.detail] : [];
  var card = item.card;
  var rowDetail = card && card.matches && card.matches("tr") ? stripGenericListControlPhrases(item.detail) : "";
  if (rowDetail) {
    if (!item.tableCells && !item.tableRowDetail) return [rowDetail];
    if (item.tableReferenceDetail == null) {
      item.tableReferenceDetail = stripGenericListControlPhrases(listTableRowDetail(card, item.text, item.tableCells, { url: item.url }, readTableHeaders));
    }
    return [item.tableReferenceDetail];
  }

  var compactMetadata = listCompactMetadataRow(card, item);
  var socialFields = listItemSocialFields(item);
  var ownedMetadata = listOwnedCardMetadataContext(card);
  var selectedSources = primaryRecordKeys && primaryRecordKeys.recordContext.selectedSources;
  var headlineMetadata = socialRecordHeadlineMetadata(item, selectedSources);
  var compactSummary = listCompactMetadataFollowingField(
    card,
    compactMetadata,
    "[class*='summary'], [class*='description'], [class*='excerpt'], p",
    item.summary
  );
  var imageContext = listSelectedRecordImageContext(item, primaryRecordKeys);
  var headlineValues = headlineMetadata && [
    headlineMetadata.hasAuthor ? "" : socialFields.author,
    headlineMetadata.values.join(" - ")
  ].filter(Boolean).join(" - ");
  var contextValues = [
    listCompactMetadataRepresents(compactMetadata, item.category) ? "" : item.category,
    item.contextHeading,
    compactSummary ? "" : item.summary,
    ownedMetadata ? ownedMetadata.values.join(" - ") : headlineValues || socialFields.author,
    ownedMetadata || headlineMetadata && headlineMetadata.hasDate ||
      listCompactMetadataContains(compactMetadata, socialFields.timeNode) ? "" : socialFields.time,
    listCompactMetadataContains(compactMetadata, socialFields.scoreNode) ? "" : socialFields.score,
    socialFields.replyCount,
    socialFields.community,
    imageContext ? imageContext.markdown : item.image,
    item.caption
  ];
  var detailCard = item.supplementalCard || card;
  var supplementalDetail = listExactPrimaryAliasDetail(item.detail, item) ? "" :
    listSupplementalDetail(item, contextValues, detailCard, primaryUrls, primaryRecordKeys, imageContext, ownedMetadata);
  if (listExactPrimaryAliasDetail(supplementalDetail, item)) supplementalDetail = "";
  if (supplementalDetail) contextValues.push(supplementalDetail);
  if (item.contextHeading && item.summary) {
    var contextHeadingIndex = contextValues.indexOf(item.contextHeading);
    var summaryIndex = contextValues.indexOf(item.summary);
    if (contextHeadingIndex !== -1 && summaryIndex !== -1 && contextHeadingIndex !== summaryIndex) {
      contextValues[contextHeadingIndex] = normalizeText(item.contextHeading + " " + item.summary);
      contextValues[summaryIndex] = "";
      contextValues.forEach(function(value, index) {
        if (index !== contextHeadingIndex && normalizeText(value) === normalizeText(item.contextHeading)) {
          contextValues[index] = "";
        }
      });
    }
  }
  var values = contextValues.filter(function(value) {
    return value && !listEmptyRepresentedReference(value, primaryUrls);
  }).filter(function(value, index, values) {
    return values.indexOf(value) === index;
  });
  if (socialFields.authorNode && socialFields.author && values.indexOf(socialFields.author) !== -1 &&
      contextValues.filter(function(value) { return value === socialFields.author; }).length === 1) {
    Object.defineProperty(values, "__fetchUtilAuthorField", {
      value: { node: socialFields.authorNode, value: socialFields.author }
    });
  }
  return values;
}

var listMarkdown = function(items, primaryUrls, primaryRecordKeys) {
  primaryUrls = primaryUrls || new Set(items.map(function(item) {
    var url = materializedHttpUrl(item.url || "");
    return url && listCanonicalKey(url);
  }).filter(Boolean));
  primaryRecordKeys = primaryRecordKeys || listPrimaryRecordKeys(items);
  var readTableHeaders = tableIndexHeaderReader();
  return items.map(function(item) {
    if (item.sourceOrderedHomepageArticle) {
      return "\n\n" + sourceOrderedRepeatedRecordMarkdown(Object.assign({}, item, {
        card: item.sourceOrderedHomepageArticle
      })) + "\n\n";
    }
    if (item.sourceOrderedLegacyTableRecord) {
      return "\n\n" + legacyListTableRecordMarkdown(item.sourceOrderedLegacyTableRecord) + "\n\n";
    }
    var referenceOwner = item.card && listSelectedReferenceContextOwner(item.card, primaryRecordKeys.recordContext);
    if (referenceOwner) {
      return referenceOwner === item ? "\n\n" + listSelectedReferenceGroupMarkdown(item.card, primaryRecordKeys.recordContext) + "\n\n" : "";
    }
    if (item.sourceOrderedRepeatedRecord && item.card) {
      return "\n\n" + sourceOrderedRepeatedRecordMarkdown(item) + "\n\n";
    }
    if (item.sourceOrderedHeadingCard && item.card) {
      var headingCard = listRecordCloneWithTimeDeclarations(item.card);
      return "\n\n" + markdownFor(listHtmlWithoutUnsafeDestinations(headingCard)).trim() + "\n\n";
    }
    if (item.sourceOrderedStructuredCard && item.card) {
      return markdownFor(listHtmlWithoutUnsafeDestinations(item.card)).trim();
    }
    var line = "- " + listItemNamedTarget(item) + markdownLink(item.displayText || item.text, item.url);
    var context = listItemContextValues(item, primaryUrls, primaryRecordKeys, readTableHeaders).join(" - ");
    if (context) line += " - " + context;
    return listBylineThumbnailReferences(item, true).concat(line, listBylineThumbnailReferences(item, false)).join("\n");
  }).join("\n");
};
