.pragma library

// Insertion order is the eviction order. Keep the active wallpapers even
// when a background scan fills the cache with other files.
function put(cache, key, value, limit, pinned) {
    const next = Object.assign({}, cache);
    delete next[key];
    next[key] = value;
    return trim(next, limit, pinned);
}

function trim(cache, limit, pinned) {
    const next = Object.assign({}, cache);
    const keys = Object.keys(next);
    let excess = keys.length - limit;
    for (const key of keys) {
        if (excess <= 0)
            break;
        if ((pinned || []).includes(key))
            continue;
        delete next[key];
        excess--;
    }
    return next;
}
