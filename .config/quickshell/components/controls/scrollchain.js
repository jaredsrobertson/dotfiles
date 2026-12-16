.pragma library

// Flickable -> its SmoothScroll, so an inner list at its edge can hand the
// rest of a scroll to the scroll area around it (browser-style chaining).
const owners = new Map();

function set(flickable, scroller) { owners.set(flickable, scroller); }

function drop(flickable, scroller) {
    if (owners.get(flickable) === scroller) owners.delete(flickable);
}

function outer(flickable) {
    for (let p = flickable ? flickable.parent : null; p; p = p.parent) {
        const s = owners.get(p);
        if (s) return s;
    }
    return null;
}
