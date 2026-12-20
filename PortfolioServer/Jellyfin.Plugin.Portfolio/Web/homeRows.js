/*
 * Portfolio's rows on Jellyfin's web Home. Home Screen Sections draws each row as a section of its own, named
 * PortfolioHomeRow01 and on, with the server's items; this lays Seerr's titles among them, in the row's order, and
 * requests them through Portfolio's plugin. It reads only what the web client's items container is given to draw
 * with (fetchData, getItemsHtml) and the cards it draws, never a name the web client's build makes up, so if the
 * web client changes, its rows still show the server's items, without Seerr's.
 */
(function () {
    'use strict';

    if (window.portfolioHomeRows) {
        return;
    }
    window.portfolioHomeRows = true;

    var sectionPattern = /^PortfolioHomeRow(\d+)$/;
    var imagePath = /^\/[A-Za-z0-9._-]+$/;
    var answer = null;
    var asking = null;
    var drawnEarly = [];
    var requested = {};

    function apiClient() {
        return window.ApiClient;
    }

    function slotOf(container) {
        var section = container.closest ? container.closest('.verticalSection') : null;
        if (!section) {
            return 0;
        }
        for (var index = 0; index < section.classList.length; index++) {
            var match = sectionPattern.exec(section.classList[index]);
            if (match) {
                return parseInt(match[1], 10);
            }
        }
        return 0;
    }

    function rowOf(container) {
        var rows = answer && answer.Rows ? answer.Rows : [];
        for (var index = 0; index < rows.length; index++) {
            if (rows[index].Slot === container.portfolioSlot) {
                return rows[index];
            }
        }
        return null;
    }

    // Asks for the rows of this visit, then draws again the rows drawn before they came that have Seerr's titles.
    function ask() {
        var client = apiClient();
        if (!client) {
            return;
        }
        answer = null;
        var thisAsk = client.getJSON(client.getUrl('Portfolio/Home/WebRows'));
        asking = thisAsk;
        thisAsk.then(function (rows) {
            if (asking !== thisAsk) {
                return;
            }
            asking = null;
            answer = rows && rows.Rows ? rows : { Rows: [] };
            var early = drawnEarly;
            drawnEarly = [];
            early.forEach(function (container) {
                if (document.documentElement.contains(container) && rowOf(container) && container.refreshItems) {
                    container.refreshItems();
                }
            });
        }, function () {
            if (asking === thisAsk) {
                asking = null;
                answer = { Rows: [] };
                drawnEarly = [];
            }
        });
    }

    function element(tag, className, parent) {
        var made = document.createElement(tag);
        if (className) {
            made.className = className;
        }
        if (parent) {
            parent.appendChild(made);
        }
        return made;
    }

    // The shape of the row's cards, from one the web client drew, else a poster's.
    function shapeOf(card) {
        var shapes = ['overflowPortrait', 'overflowBackdrop', 'overflowSquare', 'portrait', 'backdrop', 'square'];
        for (var index = 0; card && index < shapes.length; index++) {
            if (card.classList.contains(shapes[index] + 'Card')) {
                return shapes[index];
            }
        }
        return 'overflowPortrait';
    }

    function isRequested(title) {
        return requested[title.Kind + ':' + title.TmdbId] || title.Status === 2 || title.Status === 3;
    }

    function seerrCard(title, shape) {
        var isWide = /backdrop/i.test(shape);
        var card = element('div', 'card ' + shape + 'Card card-hoverable portfolioSeerrCard');
        card.setAttribute('data-portfolio-title', title.Kind + ':' + title.TmdbId);
        var box = element('div', 'cardBox cardBox-bottompadded', card);
        var scalable = element('div', 'cardScalable', box);
        element('div', 'cardPadder cardPadder-' + shape, scalable);
        var image = element('div', 'cardImageContainer coveredImage cardContent', scalable);
        var path = isWide && title.BackdropPath ? title.BackdropPath : title.PosterPath;
        if (path && imagePath.test(path)) {
            image.style.backgroundImage = 'url("https://image.tmdb.org/t/p/' + (isWide ? 'w780' : 'w342') + path + '")';
        } else {
            image.classList.add('defaultCardBackground');
        }
        if (title.Overview) {
            image.title = title.Overview;
        }
        var button = element('button', 'portfolioSeerrRequest paper-icon-button-light', scalable);
        button.type = 'button';
        button.style.cssText = 'position:absolute;right:.4em;bottom:.4em;background:rgba(0,0,0,.6);border-radius:50%;';
        element('span', 'material-icons', button).setAttribute('aria-hidden', 'true');
        showRequest(button, isRequested(title) ? 'requested' : 'request');
        element('bdi', null, element('div', 'cardText cardTextCentered cardText-first', box)).textContent = title.Name;
        element('bdi', null, element('div', 'cardText cardTextCentered cardText-secondary', box)).textContent = title.Year ? String(title.Year) : '';
        return card;
    }

    function showRequest(button, state, message) {
        var icon = button.firstChild;
        var words = { request: 'Request', requesting: 'Requesting…', requested: 'Requested', failed: message || 'Couldn’t request it' };
        var icons = { request: 'add', requesting: 'hourglass_empty', requested: 'schedule', failed: 'error_outline' };
        icon.className = 'material-icons ' + icons[state];
        button.title = words[state];
        button.setAttribute('aria-label', words[state]);
        button.disabled = state === 'requesting' || state === 'requested';
    }

    // The row as the web client drew it, with Seerr's titles laid among its cards in the row's order. As drawn if it
    // has no Seerr titles, or if it isn't drawn as one card for each item.
    function withSeerr(container, html, items) {
        if (!answer) {
            if (drawnEarly.indexOf(container) < 0) {
                drawnEarly.push(container);
            }
            if (!asking) {
                ask();
            }
            return html;
        }
        var row = rowOf(container);
        if (!row) {
            return html;
        }
        // A template, so nothing in the cards loads while they're laid out.
        var drawn = element('template');
        drawn.innerHTML = html;
        var cards = Array.prototype.slice.call(drawn.content.children);
        var byId = {};
        cards.forEach(function (card) {
            var id = card.getAttribute('data-id');
            if (id) {
                byId[id] = card;
            }
        });
        if (Object.keys(byId).length !== cards.length || cards.length !== (items ? items.length : 0)) {
            return html;
        }
        var shape = shapeOf(cards[0]);
        var laid = element('template');
        row.Titles.forEach(function (title) {
            if (title.ItemId) {
                if (byId[title.ItemId]) {
                    laid.content.appendChild(byId[title.ItemId]);
                    delete byId[title.ItemId];
                }
            } else if (title.Seerr) {
                laid.content.appendChild(seerrCard(title.Seerr, shape));
            }
        });
        cards.forEach(function (card) {
            if (byId[card.getAttribute('data-id')]) {
                laid.content.appendChild(card);
            }
        });
        // The web client hides a row with no items of the server's; one of Seerr's alone shows.
        if (laid.content.children.length && container.parentContainer) {
            container.parentContainer.classList.remove('hide');
        }
        return laid.innerHTML;
    }

    // Draws a row of Portfolio's with Seerr's titles from now on, however the web client hands it what to draw with.
    function follow(container, slot) {
        container.portfolioSlot = slot;
        // Drawn already, before this could follow it: drawn again once the rows come, if Seerr's titles are in it.
        if (container.children.length && drawnEarly.indexOf(container) < 0) {
            drawnEarly.push(container);
        }
        var drawItems = container.getItemsHtml;
        Object.defineProperty(container, 'getItemsHtml', {
            configurable: true,
            get: function () {
                if (!drawItems) {
                    return drawItems;
                }
                return function (items) {
                    var html = drawItems.apply(container, arguments);
                    try {
                        return withSeerr(container, html, items);
                    } catch (error) {
                        console.error('Portfolio: couldn’t lay Seerr’s titles in a row', error);
                        return html;
                    }
                };
            },
            set: function (value) {
                drawItems = value;
            }
        });
    }

    function find(node) {
        if (node.nodeType !== 1) {
            return false;
        }
        var containers = node.classList.contains('itemsContainer') ? [node] : node.querySelectorAll('.itemsContainer');
        var found = false;
        for (var index = 0; index < containers.length; index++) {
            var container = containers[index];
            var slot = container.portfolioSlot ? 0 : slotOf(container);
            if (slot) {
                follow(container, slot);
                found = true;
            }
        }
        return found;
    }

    if (find(document.documentElement)) {
        ask();
    }

    new MutationObserver(function (records) {
        var found = false;
        records.forEach(function (record) {
            for (var index = 0; index < record.addedNodes.length; index++) {
                found = find(record.addedNodes[index]) || found;
            }
        });
        // Each visit of Home draws its sections anew, and its rows are asked for again.
        if (found) {
            ask();
        }
    }).observe(document.documentElement, { childList: true, subtree: true });

    function request(button) {
        var card = button.closest('.portfolioSeerrCard');
        var key = card ? card.getAttribute('data-portfolio-title') : null;
        var client = apiClient();
        if (!key || !client || requested[key]) {
            return;
        }
        var parts = key.split(':');
        var body = { mediaType: parts[0], mediaId: parseInt(parts[1], 10) };
        if (parts[0] === 'tv') {
            body.seasons = 'all';
        }
        showRequest(button, 'requesting');
        client.ajax({
            type: 'POST',
            url: client.getUrl('Portfolio/Seerr/api/v1/request'),
            data: JSON.stringify(body),
            contentType: 'application/json'
        }).then(function () {
            requested[key] = true;
            var buttons = document.querySelectorAll('.portfolioSeerrCard[data-portfolio-title="' + key + '"] .portfolioSeerrRequest');
            Array.prototype.forEach.call(buttons, function (each) {
                showRequest(each, 'requested');
            });
        }, function (response) {
            // Someone asked for it meanwhile.
            if (response && response.status === 409) {
                requested[key] = true;
                showRequest(button, 'requested');
                return;
            }
            var said = response && response.json ? response.json() : Promise.reject();
            said.then(function (failure) {
                showRequest(button, 'failed', failure && (failure.message || failure.error));
            }, function () {
                showRequest(button, 'failed');
            });
        });
    }

    document.addEventListener('click', function (event) {
        var button = event.target && event.target.closest ? event.target.closest('.portfolioSeerrRequest') : null;
        if (!button) {
            return;
        }
        event.preventDefault();
        event.stopPropagation();
        if (!button.disabled) {
            request(button);
        }
    }, true);
}());
