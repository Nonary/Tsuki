# 0007 · Plugins side by side

**Problem.** Every contract held one provider. A zoom plugin and a pointer plugin could not both be installed, although neither replaces the other. A list that the user has to sort only moves the problem: they cannot know which plugin should come first.

**Decision.**

1. Load order never matters. Wherever plugins can each have their own thing, they do: a drawing surface, a thread, a settings page, an image.
2. A plugin that wants to control something alone claims it by name. Claims are as small as the thing itself, so a zoom and a split screen do not clash, and neither do two keys.
3. A binding can claim an operation exclusively or opt into stacking where the contract supports it. All claimants must allow stacking. A dependency gives a consumer access to a declared API. A separate `yieldTo` entry releases a claim while that dependency is available. Older bindings can still use [versioned support](../core-plugins.md#support-another-plugin) in the absence of explicit claim modes and dependencies.
4. If nobody resolved it, the user picks once. Until then only the plugin bound by the plain `<slot>.json` runs, or none. There is no list to sort, and no question without a clash.
5. The host opens, resets and closes every plugin. Everything else goes to the front plugin, and what that one leaves out goes to the one behind it. If the front fails, the one behind carries on alone.
6. Name calls after what the host owns. Drawing gets surfaces, images and a rectangle. There is no split-screen, zoom or cursor call.
7. The host keeps the final Present, held input, keys and limits. Stock VRR claims timing exclusively. A drawing plugin can still add an overlay.
8. Never leave out a plugin that checks a request before it is sent. That clash stops the request instead.

**Rejected.** User-sorted lists and arbitrary priority numbers could let a provider bypass another provider’s choice.

**Limits.** Stacking covers pacing, filters, drawing and desktop input. Protocol files merge compatible declarations and preserve mandatory request checks. Controller input does not reach a drawing layer’s menu.
