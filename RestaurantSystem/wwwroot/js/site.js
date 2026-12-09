// FFG Restaurant — page-wide behaviour.
//
// Loaded from <head> with `defer`, so it runs after Bootstrap's bundle and
// before DOMContentLoaded. Keep this file to behaviour; all other page
// JavaScript lives inline in its .cshtml view (see Agent.md §8).

// ---------------------------------------------------------------------------
// Header menu
//
// The nav needs Bootstrap's bundle for the collapse and the user dropdown. That
// bundle loads at the end of <body>, so a click on the menu button or the user
// chip while the page is still loading used to do nothing at all.
//
// This one listener is attached immediately: on a click it waits for the bundle
// (normally already there), opens the menu, and then lets the click through to
// Bootstrap's own handler, which owns the state from that point on.
// ---------------------------------------------------------------------------
(function () {
    var WAIT_MS = 3000;
    var STEP_MS = 50;

    function whenBootstrapReady(callback, waited) {
        if (typeof window.bootstrap !== "undefined") {
            callback();
            return;
        }
        waited = (waited || 0) + STEP_MS;
        if (waited > WAIT_MS) return;
        setTimeout(function () { whenBootstrapReady(callback, waited); }, STEP_MS);
    }

    function openCollapse(link) {
        var menu = document.getElementById("ffgNavbar");
        if (!menu || !window.bootstrap || !window.bootstrap.Collapse) return;
        window.bootstrap.Collapse.getOrCreateInstance(menu, { toggle: false }).show();
    }

    function openUserMenu(link) {
        if (!window.bootstrap || !window.bootstrap.Dropdown) return;
        window.bootstrap.Dropdown.getOrCreateInstance(link, { autoClose: true }).show();
    }

    function isUserMenuLink(link) {
        return !!(link && link.matches && link.matches(".navbar .nav-item.dropdown > .dropdown-toggle"));
    }

    // Capture phase, so this runs before Bootstrap's delegated handlers and can
    // make sure the bundle exists before the click reaches them.
    document.addEventListener("click", function (event) {
        var target = event.target;
        if (!target || !target.closest) return;

        var toggler = target.closest(".ffg-navbar .navbar-toggler");
        var userMenu = target.closest(".navbar .nav-item.dropdown > .dropdown-toggle");

        if (!toggler && !userMenu) return;
        if (typeof window.bootstrap !== "undefined") return; // Bootstrap is ready; leave it alone.

        if (userMenu) {
            event.preventDefault();
            whenBootstrapReady(function () { openUserMenu(userMenu); });
        } else {
            whenBootstrapReady(function () { openCollapse(toggler); });
        }
    }, true);

    // Clicking anywhere in the open menu that is not a real link takes focus
    // back out of the toggler. A <div> does not blur on click, so the focus ring
    // stayed around the menu button after the user clicked the open menu.
    document.addEventListener("click", function (event) {
        var toggler = document.querySelector(".ffg-navbar .navbar-toggler");
        var menu = document.getElementById("ffgNavbar");
        if (!toggler || !menu || !menu.classList.contains("show")) return;
        if (event.target === toggler || !menu.contains(event.target)) return;
        if (event.target.closest("a, button, input, select, textarea, label")) return;

        var active = document.activeElement;
        if (active && active.blur) active.blur();
    });

    // Escape closes the open panel and hands focus back to the menu button, the
    // way a disclosure is expected to behave. (This sits outside the click
    // handler above on purpose: keyboard input is not a click, so it never runs
    // the bundle-waiting path.)
    document.addEventListener("keydown", function (event) {
        if (event.key !== "Escape") return;
        var toggler = document.querySelector(".ffg-navbar .navbar-toggler");
        var menu = document.getElementById("ffgNavbar");
        if (!toggler || !menu || !menu.classList.contains("show")) return;
        if (!window.bootstrap || !window.bootstrap.Collapse) return;
        window.bootstrap.Collapse.getOrCreateInstance(menu, { toggle: false }).hide();
        toggler.focus();
    });
})();
