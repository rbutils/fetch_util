  var projectedPhysicalCloneDocument = null;

  function projectedPhysicalShallowClone(source) {
    return projectedPhysicalCloneDocument ? projectedPhysicalCloneDocument.importNode(source, false) : source.cloneNode(false);
  }

  function visibilityPrunedPhysicalClone(source, sourceProjection, collectionFlow) {
    // Stateful properties and template contents keep the ordinary native deep
    // copy contract. Other physical nodes are copied only after the ordinary
    // pruner has accepted their parent, without reparsing their source topology.
    var context = inertDomWorkContext;
    var descriptor = Object.getOwnPropertyDescriptor(Node.prototype, "cloneNode");
    // An own getter or method on the root must be observed only by the ordinary
    // deep-clone call; even reading it for a preflight could have side effects.
    var prototype = source;
    while (prototype && prototype !== Node.prototype) {
      if (Object.getOwnPropertyDescriptor(prototype, "cloneNode")) return null;
      prototype = Object.getPrototypeOf(prototype);
    }
    if (!context || !context.replacesCloning || !descriptor || descriptor.value !== context.projectedCloneMethod ||
        prototype !== Node.prototype ||
        source.querySelector("input, select, textarea, template, canvas")) return null;
    var previous = projectedPhysicalCloneDocument;
    try {
      projectedPhysicalCloneDocument = context.workingDocument;
      var clone = context.projectedCloneMethod.call(source, false);
      pruneHiddenClone(source, clone, null, null, false, null, null,
        collectionFlow === true, sourceProjection, true, true);
      return clone;
    } finally {
      projectedPhysicalCloneDocument = previous;
    }
  }
