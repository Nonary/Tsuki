# 0007 · Plugins side by side

**Problem.** Every contract held one provider. A zoom plugin and a pointer plugin could not both be installed, although neither replaces the other. A list that the user has to sort only moves the problem: they cannot know which plugin should come first.

**Decision.**

1. Load order never matters. Wherever plugins can each have their own thing, they do: a drawing surface, a thread, a settings page, an image.
2. A plugin that wants to control something alone claims it by name. Claims are as small as the thing itself, so a zoom and a split screen do not clash, and neither do two keys.
3. When two plugins want the same thing, the author of the newer one can resolve it by declaring support for the other, with a version range. The new plugin goes in front and gets the other one's functions. The other one does not change and is not asked.
4. If nobody resolved it, the user picks once. Until then only the plugin bound by the plain `<slot>.json` runs, or none. There is no list to sort, and no question without a clash.
5. The host opens, resets and closes every plugin. Everything else goes to the front plugin, and what that one leaves out goes to the one behind it. If the front fails, the one behind carries on alone.
6. Name calls after what the host owns. Drawing gets surfaces, images and a rectangle. There is no split-screen, zoom or cursor call.
7. The host keeps the final Present, held input, keys and limits. VRR needs no priority over other plugins, since no other contract can present. A pacing plugin that supports `core.vrr` can change the target, but the host still checks the deadline.
8. Never leave out a plugin that checks a request before it is sent. That clash stops the request instead.

**Rejected.** A user-sorted order, because it asks a question that most users cannot answer. Priority numbers, because every author picks the highest. Resolving clashes in the older plugin, because its author cannot know what comes later. Stacked video filters, because each result depends on the order.

**Limits.** Drawing exists for D3D11 only. Support covers pacing, filters, drawing, desktop input and protocol data. Controller input does not reach a menu. Choosing a target for input from several players, several audio inputs and plugin panels in the launcher are not covered.
