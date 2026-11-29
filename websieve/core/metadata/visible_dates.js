function visiblePublishedTimeRoots() {
  var path = location.pathname || "/";
  if (path !== "/" && !/^\/index\.(?:html?|php|aspx?)$/i.test(path)) return visibleMetadataRoots();

  var roots = [];
  document.querySelectorAll("[itemprop='articleBody'], article[role='main']").forEach(function(node) {
    var root = node.closest("article, [role='main'], main") || node;
    if (roots.indexOf(root) === -1 && textLength(root) >= 80) roots.push(root);
  });
  return roots;
}

function visiblePublishedTimeField(node) {
  var contentSelector = "article, main, [role='main'], [itemprop='articleBody'], .entry-content, .post-content";
  if (node.matches("h1, h2, h3, h4, h5, h6") &&
      !node.matches("[itemprop~='datePublished' i], [itemprop~='dateModified' i]")) return false;
  if (node.matches(contentSelector) || node.matches("a.answer_timestamp[href]") ||
      node.closest("aside, [role='complementary'], button, input, select, textarea, [role='button']") ||
      visiblePublicationSchedule(node) || visibleForeignPublicationCard(node)) return false;
  return !node.querySelector(contentSelector + ", h1, h2, h3, h4, h5, h6, figure, blockquote, pre, table");
}

function visiblePublicationSchedule(node) {
  return node.matches(
    "[itemprop~='startDate' i], [itemprop~='endDate' i], " +
    "[class~='event-start-date' i], [class~='event-end-date' i]"
  ) || !!node.closest(
    "[itemprop~='startDate' i], [itemprop~='endDate' i], " +
    "[class~='event-start-date' i], [class~='event-end-date' i], " +
    "[itemtype$='Event' i], [role='calendar' i], [role='grid'][aria-label*='calendar' i], " +
    "date-calendar-component, [class~='event-schedule' i], [id='event-schedule' i], " +
    "[class~='calendar-widget' i], [data-widget='calendar' i]"
  );
}

function visibleForeignPublicationCard(node) {
  var recordSelectors = [
    "article", "[itemtype*='Article' i]", "[class*='teaser' i]", "[class*='card' i]",
    "[class*='story' i]", "[class*='news-item' i]", "[class*='record' i]"
  ].join(", ");
  var canonical;
  try {
    canonical = new URL(materializedCanonicalUrl() || location.href);
  } catch (_error) {
    return false;
  }
  if (visibleForeignRowDate(node, canonical) || visibleForeignTitledRecordDate(node, canonical)) return true;

  var record = node.closest(recordSelectors);
  if (record) {
    var localHeadings = Array.from(record.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(heading) {
      return !elementVisuallyHidden(heading) && heading.closest(recordSelectors) === record;
    });
    var pageHeadings = Array.from(document.querySelectorAll("h1")).filter(function(heading) {
      return !elementVisuallyHidden(heading) && normalizeText(heading.textContent || "");
    });
    var localPageHeadline = pageHeadings.length === 1 && localHeadings.indexOf(pageHeadings[0]) !== -1 &&
      record.contains(pageHeadings[0]) ? pageHeadings[0] : null;
    if (localPageHeadline && !visibleForeignPublicationHeading(localPageHeadline, canonical)) return false;
    if (localHeadings.length === 1 && visibleForeignPublicationHeading(localHeadings[0], canonical)) return true;
  }

  var records = new Set();
  var scope = node.closest("main, [role='main']");
  if (!scope) return false;
  Array.from(scope.querySelectorAll("h1, h2, h3, h4, h5, h6")).forEach(function(heading) {
    var owner = heading.closest(recordSelectors);
    if (!owner || owner === record || elementVisuallyHidden(heading) ||
        !visibleForeignPublicationHeading(heading, canonical)) return;
    records.add(owner);
  });
  return records.size > 1 && !Array.from(records).some(function(owner) { return owner.contains(node); });
}

function visibleForeignPublicationHeading(heading, canonical) {
  var link = heading.matches("a[href]") ? heading : heading.closest("a[href]") || heading.querySelector("a[href]");
  if (!link) return false;
  try {
    var target = new URL(link.getAttribute("href"), canonical.href);
    return target.origin !== canonical.origin || target.pathname !== canonical.pathname;
  } catch (_error) {
    return true;
  }
}

function visibleForeignRowDate(node, canonical) {
  var row = node.closest("tr");
  if (!row || row.closest("thead")) return false;
  var headers = Array.from(row.children).filter(function(cell) {
    var scope = (cell.getAttribute("scope") || "row").toLowerCase();
    return cell.matches("th") && scope === "row" && !elementVisuallyHidden(cell);
  });
  if (!headers.length) return visibleForeignLinkedDataRowDate(node, row, canonical);
  if (headers.length !== 1) return false;
  var header = headers[0];
  var links = Array.from(header.querySelectorAll("a[href]")).filter(function(link) {
    return link.closest("tr") === row && !elementVisuallyHidden(link);
  });
  return links.length === 1 && !!bylineForeignPublicationLink(links[0]) &&
    normalizeText(links[0].textContent || "") &&
    normalizeText(header.textContent || "") === normalizeText(links[0].textContent || "") &&
    visibleForeignPublicationHeading(links[0], canonical);
}

function visibleForeignLinkedDataRowDate(node, row, canonical) {
  var cell = node.closest("td");
  var table = row.closest("table");
  if (!cell || cell.closest("tr") !== row || !table) return false;
  var rows = Array.from(table.querySelectorAll("tr")).filter(function(candidate) {
    return candidate.closest("table") === table && !candidate.closest("thead") &&
      !elementVisuallyHidden(candidate);
  });
  if (rows.length < 2) return false;
  function subjects(candidate) {
    return Array.from(candidate.children).filter(function(field) {
      return field.matches("td") && field !== cell && !elementVisuallyHidden(field);
    }).flatMap(function(field) {
      var links = Array.from(field.querySelectorAll("a[href]")).filter(function(link) {
        return link.closest("td") === field && !elementVisuallyHidden(link) &&
          bylineForeignPublicationLink(link) && visibleForeignPublicationHeading(link, canonical);
      });
      return links.filter(function(link) {
        return normalizeText(link.textContent || "") &&
          normalizeText(field.textContent || "") === normalizeText(link.textContent || "");
      });
    });
  }
  return subjects(row).length > 0 && rows.some(function(other) {
    return other !== row && subjects(other).length > 0;
  });
}

function visibleForeignTitledRecordDate(node, canonical) {
  var owner = linkedPublicationBylineOwner(node);
  if (!owner) return false;
  var fields = bylineLinkedTitleFields(owner, node);
  if (fields.length !== 1) return false;
  var field = fields[0];
  var marker = [field.getAttribute("class"), field.getAttribute("data-testid")].join(" ")
    .replace(/([a-z0-9])([A-Z])/g, "$1 $2");
  var recordTitle = /(?:^|[\s_:.-])(?:item|record|resource|entry|card|post|article|story|news)[\s_:.-]+(?:title|headline|subject)(?:$|[\s_:.-])/i.test(marker);
  return recordTitle && visibleForeignPublicationHeading(field, canonical);
}

function visiblePublicationDateLike(value) {
  var text = normalizeText(value || "");
  if (!text || text.length > 120) return false;

  var digit = "[0-9\\u0660-\\u0669\\u06f0-\\u06f9]";
  var number = digit + "+";
  var monthName = "\\p{L}[\\p{L}\\p{M}.'’\\-]*";
  if (new RegExp(number + "年\\s*" + number + "月\\s*" + number + "日?", "u").test(text)) return true;
  if (new RegExp(number + "[./-]" + number + "(?:[./-]" + number + ")?").test(text)) return true;
  if (new RegExp("(?:^|\\s)" + number + "\\s+" + monthName + "(?:\\s*[,،]?\\s*" + digit + "{2,4})?(?:\\s|$)", "u").test(text)) return true;
  if (new RegExp("(?:^|\\s)" + monthName + "\\s+" + number + "(?:st|nd|rd|th)?(?:\\s*[,،]?\\s*" + digit + "{2,4})?(?:\\s|$)", "iu").test(text)) return true;
  if (/(?:\b(?:today|yesterday|tomorrow|now|just now|ago|hace|há|seit|vor|il y a)\b|\b\d+\s*(?:seconds?|minutes?|hours?|days?|weeks?|months?|years?)\s+ago\b|(?:前|前に|منذ))/i.test(text)) return true;
  return new RegExp("(?:^|\\s)" + number + ":" + number + "(?::" + number + ")?(?:\\s?(?:am|pm|a\\.m\\.|p\\.m\\.))?(?:\\s|$)", "i").test(text);
}

function visibleInlineHeaderDateFields(header) {
  if (!header || elementVisuallyHidden(header) || header.closest("aside, nav, [role='complementary']")) return [];
  return Array.from(header.querySelectorAll("strong, b, span, time")).map(function(node) {
    var previous = node.previousSibling;
    if (!previous || previous.nodeType !== Node.TEXT_NODE || elementVisuallyHidden(node)) return null;
    var label = normalizeText(previous.textContent || "");
    if (!/^(?:published|updated|last updated|atualizad[oa]|publicad[oa]|actualizado|aggiornato)(?:\s+(?:on|at|em|el|às))?\s*:?$/i.test(label)) return null;
    var value = normalizeText(node.textContent || "");
    if (!/^(?:\d{1,2}[./-]\d{1,2}[./-]\d{4}|\d{4}-\d{2}-\d{2})(?:\s+(?:(?:at|às)\s+)?\d{1,2}:\d{2}(?::\d{2})?)?$/i.test(value)) return null;
    return { node: node, label: label, value: value };
  }).filter(Boolean);
}

function visibleInlineDateHeader() {
  var headings = Array.from(document.querySelectorAll("h1")).filter(function(node) { return !elementVisuallyHidden(node); });
  var headers = headings.map(function(heading) { return heading.closest("header, .entry-header, .post-header"); }).filter(function(header, index, all) {
    return header && all.indexOf(header) === index && visibleInlineHeaderDateFields(header).length;
  });
  if (headers.length !== 1) return null;
  var header = headers[0];
  var owner = header.closest("article");
  var headline = header.matches("h1") ? header : header.querySelector("h1");
  if (headings.some(function(heading) {
    return heading !== headline && (!owner || heading.closest("article") !== owner ||
      normalizeText(heading.textContent) !== normalizeText(headline.textContent));
  })) return null;
  return header;
}

function visibleInlinePublishedTime(roots) {
  var header = visibleInlineDateHeader();
  if (!header || !roots.some(function(root) { return root.contains(header); })) return null;
  var fields = visibleInlineHeaderDateFields(header);
  return fields.length ? fields[0].value : null;
}

function visiblePublishedTime(content) {
  var readerParagraphs = content && content.sourceOwnedReaderBodyParagraphSources;
  if (Array.isArray(readerParagraphs)) {
    var selectedAnswerDate = sourceOwnedReaderAnswerPublicationTime(
      readerParagraphs, materializedCanonicalUrl(), content.title || ""
    );
    if (selectedAnswerDate) return selectedAnswerDate;
  } else if (!content) {
    var questionHeadline = Array.from(document.querySelectorAll("h1")).filter(function(node) {
      return !elementVisuallyHidden(node);
    })[0];
    var leadingAnswerDate = questionHeadline &&
      sourceOwnedLeadingQuestionAnswerPublicationTime(questionHeadline.textContent || "", materializedCanonicalUrl());
    if (leadingAnswerDate) return leadingAnswerDate;
  }

  var roots = visiblePublishedTimeRoots();
  var fields = [
      "[itemprop='datePublished']",
      "[itemprop='dateModified']",
      "[class*='pubdate' i]",
      "[class*='published-date' i]",
      "[class*='published_at' i]",
      "[class*='published-at' i]",
      "[class*='publication-date' i]",
      "[class*='fecha' i]",
      "[class*='data-publicacao' i]",
      "[class*='data-publicação' i]",
      "[class*='datum' i]",
      "[class*='tarih' i]",
      "[class*='date' i]",
      "[class*='time' i]",
      "[class*='publish' i]",
      "[class*='posted' i]",
      "[data-testid*='date' i]",
      "time"
    ];
  return firstScopedText(roots, ["time[datetime]"], "datetime", null, function(node) {
      return visiblePublishedTimeField(node) && visiblePublicationDateLike(node.getAttribute("datetime") || node.textContent || "");
    }) ||
    firstScopedText(roots, ["time[datetime]"], "datetime", null, visiblePublishedTimeField) ||
    firstScopedText(roots, fields, null, null, function(node) {
      if (!visiblePublishedTimeField(node)) return false;
      var value = node.getAttribute("datetime") || node.getAttribute("content") || node.textContent || "";
      return visiblePublicationDateLike(value);
    }) ||
    firstScopedText(roots, [
      "[itemprop='datePublished']", "[itemprop='dateModified']", "time"
    ], null, null, visiblePublishedTimeField) || visibleInlinePublishedTime(roots);
}
