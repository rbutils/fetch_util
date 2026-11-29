  function weatherWidgetText(text) {
    var normalized = normalizeText(text || "");
    if (!normalized) return false;
    if (!/(ve[ðd]ursp[áa]|weather forecast|forecast for the next|forecast for)/i.test(normalized)) return false;

    var weatherHits = normalized.match(/\b(ve[ðd]ursp[áa]|hiti|[úu]rkoma|vindur|frost|rigning|sk[ýy]ja[ðd]|temperature|precipitation|wind|rain|snow|storm)\b/ig) || [];
    return weatherHits.length >= 4;
  }

  function promotionalRailNode(node, text, linkDensity) {
    var hint = ((node.className || "") + " " + (node.id || "")).toLowerCase();
    if (!/(sidebar|rail|aside|promo|cta|recent|popular|related)/.test(hint) && !/\b(recent posts?|popular posts?|latest posts?|related posts?|get started for free|start (?:your )?free trial|try .* for free)\b/i.test(text)) return false;
    if (node.querySelectorAll("p").length >= 8 && linkDensity < 0.18 && !/(sidebar|rail|aside)/.test(hint)) return false;
    return linkDensity >= 0.18 || node.querySelectorAll("a[href]").length >= 4;
  }

  function mixedArticleRailWrapper(node, text) {
    if (!/\b(recent posts?|popular posts?|latest posts?|related posts?|get started for free|start (?:your )?free trial|try .* for free)\b/i.test(text)) return false;
    if (node.matches && node.matches("article, [itemprop='articleBody']")) return false;

    return Array.prototype.some.call(node.querySelectorAll("article, [itemprop='articleBody'], [class*='article' i], [class*='content' i], [class*='post' i]"), function(child) {
      if (child === node || child.querySelectorAll("a[href]").length >= 4) return false;
      return textLength(child) >= 1200 && child.querySelectorAll("p").length >= 5;
    });
  }

  function promotionalRailContent(content) {
    if (!content || content.contentType !== "article") return false;

    var root = document.createElement("div");
    root.innerHTML = content.html || "";
    var text = normalizeText(root.textContent || content.textContent || content.markdown || "");
    var linkText = Array.prototype.reduce.call(root.querySelectorAll("a[href]"), function(total, link) {
      return total + normalizeText(link.textContent || link.getAttribute("aria-label") || "").length;
    }, 0);
    var linkDensity = text.length > 0 ? linkText / text.length : 0;

    return promotionalRailNode(root, text, linkDensity);
  }
