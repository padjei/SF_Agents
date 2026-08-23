({
    /**
     * Flow local action entry point. Returns a Promise so the flow waits for
     * navigation to complete and routes to the fault connector if it rejects.
     */
    invoke : function(component, event, helper) {
        var recordId     = component.get("v.recordId");
        var focusNewTab  = component.get("v.focusNewTab");
        var autoMinimize = component.get("v.autoMinimizeUtility");
        var utilityLabel = component.get("v.utilityLabel");
        var workspaceAPI  = component.find("workspace");
        var utilityBarAPI = component.find("utilitybar");

        var navigateStandard = function() {
            // Fallback for standard (non-console) apps and for the case where
            // the Workspace API is unavailable.
            var navEvt = $A.get("e.force:navigateToSObject");
            navEvt.setParams({ "recordId": recordId });
            navEvt.fire();
        };

        var minimizeById = function(utilityId) {
            return utilityBarAPI.minimizeUtility({ utilityId: utilityId });
        };

        // A utility panel is "open" when its info flag says so. The property name
        // has varied across releases, so check the known candidates defensively.
        var isOpen = function(info) {
            return !!(info && (info.utilityVisible === true ||
                               info.panelVisible === true ||
                               info.isOpen === true));
        };

        // Minimize the utility bar item that hosts this flow. A flow local action
        // is headless, so getEnclosingUtilityId() returns false here; instead we
        // enumerate utilities and minimize the one that is open (or, if provided,
        // the one whose label matches). No-op outside a utility bar / on failure.
        var minimizeHostUtility = function() {
            if (autoMinimize === false || !utilityBarAPI) {
                return Promise.resolve();
            }
            // Fast path: works if this ever runs inside a utility's render tree.
            return utilityBarAPI.getEnclosingUtilityId()
                .then($A.getCallback(function(enclosingId) {
                    if (enclosingId) {
                        return minimizeById(enclosingId);
                    }
                    return utilityBarAPI.getAllUtilityInfo()
                        .then($A.getCallback(function(list) {
                            list = list || [];
                            var targets;
                            if (utilityLabel) {
                                var wanted = ("" + utilityLabel).toLowerCase();
                                targets = list.filter(function(u) {
                                    return u && u.utilityLabel &&
                                        ("" + u.utilityLabel).toLowerCase() === wanted;
                                });
                            } else {
                                targets = list.filter(isOpen);
                                // If no open flag could be read, fall back to
                                // minimizing all (minimizing a closed one is a no-op).
                                if (targets.length === 0) {
                                    targets = list;
                                }
                            }
                            return Promise.all(targets.map(function(u) {
                                return minimizeById(u.id);
                            }));
                        }));
                }))
                .catch(function() {
                    // Not inside a utility bar, or the API is unavailable. Ignore
                    // so navigation is never blocked by the minimize step.
                });
        };

        return new Promise($A.getCallback(function(resolve, reject) {
            if (!recordId) {
                reject(new Error("NavigateToRecord: recordId is required."));
                return;
            }

            workspaceAPI.isConsoleNavigation()
                .then($A.getCallback(function(isConsole) {
                    if (isConsole) {
                        // Utility-bar-safe: open a workspace tab via Workspace API,
                        // then collapse the hosting utility panel.
                        return workspaceAPI.openTab({
                            recordId: recordId,
                            focus: focusNewTab !== false
                        }).then($A.getCallback(function() {
                            return minimizeHostUtility();
                        })).then($A.getCallback(function() {
                            resolve();
                        }));
                    }
                    // Standard app: use normal Lightning navigation, then minimize
                    // the utility panel if one happens to host the flow.
                    navigateStandard();
                    minimizeHostUtility().then($A.getCallback(function() {
                        resolve();
                    }));
                }))
                .catch($A.getCallback(function(error) {
                    // If the Workspace API itself fails, try standard nav once
                    // before surfacing the error to the flow's fault path.
                    try {
                        navigateStandard();
                        resolve();
                    } catch (e) {
                        reject(error);
                    }
                }));
        }));
    }
})
