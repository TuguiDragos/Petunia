// After a copy, the button says Copied for 1.6 seconds.
const COPIED = "Copied";
const BY_HAND = "Press ⌘C";
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
const copyStatus = document.createElement("p");
copyStatus.className = "visually-hidden";
copyStatus.setAttribute("role", "status");
document.body.append(copyStatus);
// For browsers without clipboard access. Text of 16px keeps iPhones from zooming in.
const copyThroughSelection = (text) => {
  const focused = document.activeElement;
  const field = document.createElement("textarea");
  field.value = text;
  field.readOnly = true;
  field.style.cssText = "position: fixed; top: 0; left: -9999px; font-size: 16px";
  document.body.append(field);
  field.select();
  field.setSelectionRange(0, text.length);
  const copied = document.execCommand("copy");
  field.remove();
  focused.focus({ preventScroll: true });
  return copied;
};
document.querySelectorAll("[data-copy]").forEach((button) => {
  const title = button.textContent;
  button.innerHTML = '<span class="copy-icons" aria-hidden="true">'
    + '<svg class="copy-icon copy-pages" viewBox="0 0.75 16 16"><rect x="5.5" y="2.5" width="8" height="9.5" rx="1.6"/>'
    + '<path d="M10.5 12v1.4a1.6 1.6 0 0 1-1.6 1.6H4.1a1.6 1.6 0 0 1-1.6-1.6V7.6A1.6 1.6 0 0 1 4.1 6h1.4"/></svg>'
    + '<svg class="copy-icon copy-check" viewBox="0 0 16 16"><path pathLength="1" d="m3.5 8.5 3 3 6-7"/></svg></span>'
    + '<span class="copy-text" aria-hidden="true"><span></span><span class="copy-ends">'
    + '<span class="copy-end copy-asked"></span><span class="copy-end copy-said"></span></span></span>';
  const [stem, ends] = button.querySelector(".copy-text").children;
  const [asked, said] = ends.children;
  // Splits the text into letters, so they can move one by one.
  const spell = (end, text) => {
    end.replaceChildren(...[...text].map((letter, place) => {
      const piece = document.createElement("span");
      piece.className = "copy-letter";
      piece.style.setProperty("--place", place);
      piece.textContent = letter;
      return piece;
    }));
  };
  // Only the letters that change move: Cop stays, y becomes ied.
  let answer = "";
  const answerWith = (text) => {
    if (text === answer) return;
    answer = text;
    let shared = 0;
    while (shared < Math.min(title.length, text.length) && title[shared] === text[shared]) shared += 1;
    stem.textContent = title.slice(0, shared);
    spell(asked, title.slice(shared));
    spell(said, text.slice(shared));
    // Puts the new letters in place first. Reading the size makes the browser do it now.
    ends.style.width = "";
    fit(button.classList.contains("is-answering") ? said : asked);
    ends.getBoundingClientRect();
  };
  // A press scales the button, so the width is read from the layout.
  const fit = (end) => {
    const width = parseFloat(getComputedStyle(end).width);
    ends.classList.toggle("is-narrowing", width < parseFloat(getComputedStyle(ends).width));
    ends.style.setProperty("--last", Math.max((end === said ? asked : said).childElementCount - 1, 0));
    ends.style.width = `${width}px`;
  };
  // Screen readers get the whole word. The button keeps the width of the longer one, so nothing moves around it.
  button.setAttribute("aria-label", title);
  answerWith(COPIED);
  ends.style.width = "";
  button.style.minWidth = `${button.getBoundingClientRect().width}px`;
  fit(asked);
  const show = (answering, copied) => {
    button.classList.toggle("is-answering", answering);
    button.classList.toggle("is-copied", answering && copied);
    button.setAttribute("aria-label", answering ? answer : title);
    fit(answering ? said : asked);
  };
  let timer = 0;
  button.addEventListener("click", async () => {
    let copied = true;
    try {
      await navigator.clipboard.writeText(button.dataset.copy);
    } catch {
      copied = copyThroughSelection(button.dataset.copy);
    }
    answerWith(copied ? COPIED : BY_HAND);
    copyStatus.textContent = "";
    setTimeout(() => { copyStatus.textContent = answer; }, 50);
    if (copied) {
      document.dispatchEvent(new CustomEvent("petunia:cheer"));
    } else {
      const range = document.createRange();
      range.selectNodeContents(button.previousElementSibling);
      getSelection().removeAllRanges();
      getSelection().addRange(range);
    }
    show(true, copied);
    clearTimeout(timer);
    // Once the old word is back, get ready for Copied again.
    timer = setTimeout(() => {
      show(false, false);
      copyStatus.textContent = "";
      timer = setTimeout(() => answerWith(COPIED), 1600);
    }, 1600);
  });
});

// Links inside the page scroll smoothly. A scroll, a click, a key or going back stops it.
if (!reduceMotion.matches) {
  const SETTLES = 9;
  const whole = 1 - (1 + SETTLES) * Math.exp(-SETTLES);
  const root = document.documentElement;
  let glide = 0;
  const stopAt = (target) => {
    const room = parseFloat(getComputedStyle(root).scrollPaddingTop)
      + parseFloat(getComputedStyle(target).scrollMarginTop);
    const far = target.getBoundingClientRect().top + scrollY - room;
    return Math.max(0, Math.min(root.scrollHeight - innerHeight, far));
  };
  for (const type of ["wheel", "touchstart", "pointerdown", "keydown", "popstate"]) {
    addEventListener(type, () => { glide += 1; }, { passive: true });
  }
  document.addEventListener("click", (event) => {
    const link = event.target.closest('a[href^="#"]');
    if (!link || link.matches(".skip") || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    const target = document.getElementById(link.hash.slice(1));
    const address = link.hash === "#top" ? "" : link.hash;
    if (address !== location.hash) history.pushState(null, "", address || location.pathname + location.search);
    const [mine, from, typed] = [glide += 1, scrollY, event.detail === 0];
    const length = Math.min(1.25, Math.max(0.75, 0.7 + Math.abs(stopAt(target) - from) / 9000));
    let began = null;
    const step = (now) => {
      if (glide !== mine) return;
      began ??= now;
      const share = Math.min(1, (now - began) / 1000 / length);
      const gone = (1 - (1 + SETTLES * share) * Math.exp(-SETTLES * share)) / whole;
      scrollTo({ top: from + (stopAt(target) - from) * gone, behavior: "instant" });
      if (share < 1) {
        requestAnimationFrame(step);
        return;
      }
      glide += 1;
      // With the keyboard, the focus moves there too.
      if (typed) {
        target.tabIndex = -1;
        target.focus({ preventScroll: true });
      }
    };
    requestAnimationFrame(step);
    // A hidden tab gets no frames, so it jumps straight there.
    setTimeout(() => {
      if (glide !== mine) return;
      began ??= 0;
      step(Infinity);
    }, length * 1000 + 400);
  });
}

// The pictures, as a deck of cards, like Discover in the app.
{
  const book = document.querySelector(".book");
  const stage = book.querySelector(".book-stage");
  // Puts the card chosen in index.html in the middle.
  const cut = (cards) => {
    const middle = Math.floor(cards.length / 2);
    const chosen = Number(document.documentElement.dataset.card);
    return cards.map((_, index) => cards[(index + chosen - middle + cards.length) % cards.length]);
  };
  const pages = cut([...stage.querySelectorAll(".book-page")]);
  const captions = cut([...book.querySelectorAll(".book-caption")]);
  const status = book.querySelector('[role="status"]');
  const [previous, next] = book.querySelectorAll(".book-turn");
  const last = pages.length - 1;
  const reach = 2;
  const give = 0.6;
  const now = () => performance.now() / 1000;
  let shown = Math.floor(pages.length / 2);
  for (const part of [...pages, ...captions]) part.classList.remove("shown");
  for (const page of pages) page.setAttribute("aria-hidden", "true");
  Object.assign(pages[shown].querySelector("img"), { loading: "eager", fetchPriority: "high" });
  let said = shown;
  let frame = 0;
  let queued = 0;
  let drag = null;
  let scroll = null;
  let scrollEnd = 0;

  // How long a turn takes. Farther cards take longer.
  const response = (distance) => 0.36 + 0.07 * Math.log2(Math.max(1, distance));
  const still = (at) => ({ target: at, offset: 0, speed: 0, start: 0, stiffness: 0 });
  let motion = still(shown);
  const position = (spring, time) => {
    if (!spring.stiffness) return spring.target + spring.offset;
    const t = Math.max(0, time - spring.start);
    const pull = spring.speed + spring.stiffness * spring.offset;
    return spring.target + (spring.offset + pull * t) * Math.exp(-spring.stiffness * t);
  };
  const velocity = (spring, time) => {
    if (!spring.stiffness) return 0;
    const t = Math.max(0, time - spring.start);
    const pull = spring.speed + spring.stiffness * spring.offset;
    return (pull - spring.stiffness * (spring.offset + pull * t)) * Math.exp(-spring.stiffness * t);
  };
  const settled = (spring, time) => {
    return Math.abs(position(spring, time) - spring.target) < 0.0005 && Math.abs(velocity(spring, time)) < 0.005;
  };
  const heading = (spring, target, time) => {
    const at = position(spring, time);
    const stiffness = (2 * Math.PI) / response(Math.abs(target - at));
    return { target, offset: at - target, speed: velocity(spring, time), start: time, stiffness };
  };
  // Let go while moving, the deck goes on by one card at most.
  const thrown = (from, speed, time) => {
    const target = Math.min(Math.max(Math.round(from + Math.max(-1, Math.min(1, speed * 0.3))), 0), last);
    const distance = target - from;
    const stiffness =
      Math.abs(speed) >= 2 && distance * speed > 0
        ? Math.min(Math.max(2 * Math.abs(speed / distance), 5), 40)
        : (2 * Math.PI) / response(Math.abs(distance));
    return { target, offset: -distance, speed, start: time, stiffness };
  };
  // Past the first or last card, the deck resists.
  const banded = (at) => {
    const eased = (beyond) => give * (1 - 1 / ((beyond * 0.55) / give + 1));
    if (at < 0) return -eased(-at);
    if (at > last) return last + eased(at - last);
    return at;
  };
  const unbanded = (at) => {
    const undone = (beyond) => (give / 0.55) * (1 / (1 - Math.min(beyond, give * 0.999) / give) - 1);
    if (at < 0) return -undone(-at);
    if (at > last) return last + undone(at - last);
    return at;
  };

  // The page takes the colors of the card shown.
  const wear = () => {
    document.documentElement.dataset.theme = pages[shown].dataset.cover;
    document.dispatchEvent(new CustomEvent("petunia:theme"));
  };
  const named = (index) => `${captions[index].querySelector("h3").textContent}, ${index + 1} of ${pages.length}`;
  // For screen readers: each card is a slide, like Discover, 6 of 10.
  pages.forEach((page, index) => {
    page.setAttribute("role", "group");
    page.setAttribute("aria-roledescription", "slide");
    page.setAttribute("aria-label", named(index));
  });
  const show = (index) => {
    pages[shown].classList.remove("shown");
    captions[shown].classList.remove("shown");
    pages[shown].setAttribute("aria-hidden", "true");
    shown = index;
    pages[index].classList.add("shown");
    captions[index].classList.add("shown");
    pages[index].removeAttribute("aria-hidden");
    previous.setAttribute("aria-disabled", String(index === 0));
    next.setAttribute("aria-disabled", String(index === last));
    wear();
  };

  // Writes a style only when it changes.
  const written = pages.map(() => new Map());
  const put = (index, name, value) => {
    if (written[index].get(name) === value) return;
    written[index].set(name, value);
    pages[index].style.setProperty(name, value);
  };
  const draw = (time = now()) => {
    const at = position(motion, time);
    const near = [];
    pages.forEach((page, index) => {
      const distance = index - at;
      const far = Math.abs(distance);
      if (page.hidden !== far >= reach) page.hidden = far >= reach;
      if (page.hidden) return;
      near.push([far, index]);
      const side = distance < 0 ? -1 : 1;
      const progress = Math.min(far * 2, 1);
      const turned = progress * progress * (3 - 2 * progress);
      const x = side * Math.min(far, 1) * 62;
      const pose = `rotateY(${-side * turned * 52}deg) scale(${1 - turned * 0.16})`;
      put(index, "transform", `translate3d(${x}%, 0, 0) ${pose}`);
      put(index, "--shadow", String(Math.max(0, Math.min(1, reach - far))));
      put(index, "--shade", String(turned * 0.18));
      put(index, "--shade-side", String(-side));
    });
    near.sort(([a], [b]) => a - b).forEach(([, index], rank) => put(index, "z-index", String(near.length - rank)));
    const nearest = Math.min(Math.max(Math.round(at), 0), last);
    if (nearest !== shown) show(nearest);
  };
  const drawSoon = () => {
    if (queued) return;
    queued = requestAnimationFrame(() => {
      queued = 0;
      draw();
    });
  };

  // Tells screen readers which card is shown, once the deck stops.
  const settle = () => {
    if (shown === said) return;
    said = shown;
    status.textContent = named(shown);
  };

  const run = () => {
    if (frame) return;
    const tick = () => {
      frame = 0;
      const time = now();
      if (motion.stiffness && settled(motion, time)) motion = still(motion.target);
      draw(time);
      if (motion.stiffness) frame = requestAnimationFrame(tick);
      else settle();
    };
    frame = requestAnimationFrame(tick);
  };
  const go = (index) => {
    const target = Math.min(Math.max(index, 0), last);
    const time = now();
    motion = reduceMotion.matches ? still(target) : heading(motion, target, time);
    draw(time);
    if (motion.stiffness) run();
    else settle();
  };
  const turn = (offset) => go(Math.round(motion.target) + offset);
  const hold = () => {
    cancelAnimationFrame(frame);
    frame = 0;
    motion = still(position(motion, now()));
  };

  // Measured once, at the start of a drag.
  const track = (from) => ({ from, raw: from, samples: [], width: pages[shown].offsetWidth });
  const record = (tracking, at, time) => {
    tracking.samples = [...tracking.samples, [time, at]].filter(([when]) => time - when <= 0.1);
  };
  const speedOf = ({ samples }, time) => {
    const first = samples[0];
    const latest = samples[samples.length - 1];
    if (!first || time - latest[0] >= 0.06 || latest[0] - first[0] <= 0.008) return 0;
    return (latest[1] - first[1]) / (latest[0] - first[0]);
  };
  const release = (tracking, time) => {
    const at = position(motion, now());
    const spring = thrown(at, reduceMotion.matches ? 0 : speedOf(tracking, time), now());
    motion = reduceMotion.matches ? still(spring.target) : spring;
    draw();
    if (motion.stiffness) run();
    else settle();
  };

  stage.addEventListener("pointerdown", (event) => {
    if (event.button !== 0 || drag) return;
    hold();
    const pressed = pages.indexOf(event.target.closest(".book-page"));
    drag = { ...track(unbanded(motion.target)), id: event.pointerId, origin: event.clientX, pressed, moving: false };
  });
  stage.addEventListener("pointermove", (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    // The button was let go outside the deck.
    if (!event.buttons) {
      letGo(event);
      return;
    }
    const moved = event.clientX - drag.origin;
    if (!drag.moving) {
      if (Math.abs(moved) < 3) return;
      drag.moving = true;
      stage.setPointerCapture(event.pointerId);
    }
    drag.raw = drag.from - moved / (drag.width * 0.62);
    const at = banded(drag.raw);
    record(drag, at, event.timeStamp / 1000);
    motion = still(at);
    drawSoon();
  });
  const letGo = (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    const ended = drag;
    drag = null;
    const here = pages.indexOf(event.target.closest(".book-page"));
    if (event.type === "pointerup" && !ended.moving && ended.pressed >= 0 && here === ended.pressed) {
      go(ended.pressed);
    } else {
      release(ended, event.timeStamp / 1000);
    }
  };
  stage.addEventListener("pointerup", letGo);
  stage.addEventListener("pointercancel", letGo);
  // Sideways scroll turns the deck. Up and down scrolls the page.
  stage.addEventListener(
    "wheel",
    (event) => {
      if (Math.abs(event.deltaX) <= Math.abs(event.deltaY)) return;
      event.preventDefault();
      if (!scroll) {
        hold();
        scroll = track(unbanded(motion.target));
      }
      scroll.raw += event.deltaX / (scroll.width * 0.62);
      const at = banded(scroll.raw);
      record(scroll, at, event.timeStamp / 1000);
      motion = still(at);
      drawSoon();
      clearTimeout(scrollEnd);
      scrollEnd = setTimeout(() => {
        const ended = scroll;
        scroll = null;
        release(ended, now());
      }, 120);
    },
    { passive: false },
  );
  book.addEventListener("keydown", (event) => {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    const moves = { ArrowLeft: () => turn(-1), ArrowRight: () => turn(1), Home: () => go(0), End: () => go(last) };
    if (!moves[event.key]) return;
    event.preventDefault();
    moves[event.key]();
  });
  for (const button of [previous, next]) {
    button.addEventListener("click", () => {
      if (button.getAttribute("aria-disabled") !== "true") turn(Number(button.dataset.turn));
    });
  }
  book.classList.add("is-live");
  // The other pictures load after the page.
  addEventListener("load", () => pages.forEach((page) => { page.querySelector("img").loading = "eager"; }));
  show(shown);
  draw();
}

const svgPart = (name, attributes, parent) => {
  const element = document.createElementNS("http://www.w3.org/2000/svg", name);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
  parent?.append(element);
  return element;
};

const round2 = (v) => Math.round(v * 100) / 100;

// One step of a spring, the same at any frame rate.
const springToward = (position, speed, target, omega, dt) => {
  const offset = position - target;
  const pull = speed + omega * offset;
  const decay = Math.exp(-omega * dt);
  return [target + (offset + pull * dt) * decay, (speed - omega * pull * dt) * decay];
};
const CARD_RADIUS = 16;

// The outline of a card, h inside its edge, with a round cut for its mark.
const cardPath = (W, H, mark, h) => {
  const hollow = mark.radius + h;
  const reach = mark.radius + mark.lip;
  // Where the cut meets the side of the card.
  const away = Math.sqrt(Math.max(0, reach ** 2 - (W - mark.lip - mark.x) ** 2));
  const above = { x: W - mark.lip, y: mark.y - away };
  const below = { x: W - mark.lip, y: mark.y + away };
  const touch = (turn) => [
    mark.x + (hollow * (turn.x - mark.x)) / reach,
    mark.y + (hollow * (turn.y - mark.y)) / reach,
  ];
  // Smaller corners where there is little room.
  const upper = Math.min(CARD_RADIUS, Math.max(0, above.y));
  const lower = Math.min(CARD_RADIUS, Math.max(0, H - below.y));
  const parts = [`M${round2(mark.x - hollow)} ${round2(mark.y)}`];
  const to = (x, y) => parts.push(`L${round2(x)} ${round2(y)}`);
  const turn = (radius, x, y, outward) => {
    const size = round2(Math.max(0, radius));
    parts.push(`A${size} ${size} 0 0 ${outward ? 1 : 0} ${round2(x)} ${round2(y)}`);
  };
  turn(hollow, ...touch(below), false);
  turn(mark.lip - h, W - h, below.y, true);
  to(W - h, H - lower);
  turn(lower - h, W - lower, H - h, true);
  to(CARD_RADIUS, H - h);
  turn(CARD_RADIUS - h, h, H - CARD_RADIUS, true);
  to(h, CARD_RADIUS);
  turn(CARD_RADIUS - h, CARD_RADIUS, h, true);
  to(W - upper, h);
  turn(upper - h, W - h, upper, true);
  to(W - h, above.y);
  turn(mark.lip - h, ...touch(above), true);
  turn(hollow, mark.x - hollow, mark.y, false);
  return `${parts.join("")}Z`;
};

// Extra room around a card, or its border would be cut.
const LINE_ROOM = 2;
const cardLayers = () => {
  const shape = svgPart("svg", { class: "card-shape", "aria-hidden": "true" });
  const line = svgPart("svg", { class: "card-shape card-line", "aria-hidden": "true" });
  const fill = svgPart("path", { class: "fill" }, shape);
  const whole = svgPart("path", { class: "whole" }, line);
  return { shape, line, fill, whole };
};

// Draws a card. With the mark on top, it is the same shape turned on its side.
const drawCard = ({ shape, line, fill, whole }, box, origin, mark, wrapsAtTheTop = false) => {
  // Whole pixels keep the border sharp.
  const scale = devicePixelRatio;
  const snap = (v) => Math.round(v * scale) / scale;
  const left = snap(box.left);
  const top = snap(box.top);
  const width = snap(box.right) - left;
  const height = snap(box.bottom) - top;
  const inside = { ...mark, x: mark.x - left, y: mark.y - top };
  Object.assign(shape.style, {
    left: `${left - origin.left}px`,
    top: `${top - origin.top}px`,
    width: `${width}px`,
    height: `${height}px`,
  });
  Object.assign(line.style, {
    left: `${left - origin.left - LINE_ROOM}px`,
    top: `${top - origin.top - LINE_ROOM}px`,
    width: `${width + 2 * LINE_ROOM}px`,
    height: `${height + 2 * LINE_ROOM}px`,
  });
  line.style.setProperty("--mark-x", `${round2(inside.x + LINE_ROOM)}px`);
  line.style.setProperty("--mark-y", `${round2(inside.y + LINE_ROOM)}px`);
  const [W, H, placed, turn] = wrapsAtTheTop
    ? [height, width, { ...inside, x: height - inside.y, y: inside.x }, ` matrix(0 -1 1 0 0 ${round2(height)})`]
    : [width, height, inside, ""];
  fill.setAttribute("d", cardPath(W, H, placed, 0));
  fill.setAttribute("transform", turn.trim());
  whole.setAttribute("d", cardPath(W, H, placed, 0.5));
  whole.setAttribute("transform", `translate(${LINE_ROOM} ${LINE_ROOM})${turn}`);
};

// When one card grows or the window changes, all are drawn again.
const cards = [];
const drawCards = () => cards.forEach((draw) => draw());
const cardWatch = new ResizeObserver(drawCards);
addEventListener("resize", drawCards);
const keepDrawn = (card, draw) => {
  cards.push(draw);
  draw();
  cardWatch.observe(card);
};

// Questions open and close smoothly.
for (const question of document.querySelectorAll(".faq details")) {
  const summary = question.querySelector("summary");
  const answer = summary.nextElementSibling;
  const layers = cardLayers();
  summary.append(layers.shape, layers.line);
  keepDrawn(question, () => {
    const row = summary.getBoundingClientRect();
    const placed = getComputedStyle(summary, "::before");
    const size = parseFloat(placed.width);
    drawCard(layers, question.getBoundingClientRect(), row, {
      x: row.right - parseFloat(placed.right) - size / 2,
      y: row.top + parseFloat(placed.top) + size / 2,
      radius: size / 2 + parseFloat(getComputedStyle(question).getPropertyValue("--mark-gap")),
      lip: size / 4,
    });
  });

  let change = null;
  summary.addEventListener("click", (event) => {
    if (reduceMotion.matches) return;
    event.preventDefault();
    const opening = !question.open || question.classList.contains("is-closing");
    const from = question.getBoundingClientRect().height;
    change?.cancel();
    answer.getAnimations().forEach((animation) => animation.cancel());
    question.classList.toggle("is-closing", !opening);
    question.open = true;
    const to = opening ? question.offsetHeight : summary.offsetHeight;
    question.style.overflow = "hidden";
    change = question.animate({ height: [`${from}px`, `${to}px`] }, {
      duration: 340,
      easing: "cubic-bezier(0.16, 1, 0.3, 1)",
    });
    change.onfinish = () => {
      question.style.overflow = "";
      question.open = opening;
      question.classList.remove("is-closing");
      answer.getAnimations().forEach((animation) => animation.cancel());
    };
    // The answer slides in, and fades before the card closes.
    if (opening) {
      answer.animate({ opacity: [0, 1], transform: ["translateY(8px)", "none"] }, {
        duration: 420,
        delay: 60,
        easing: "cubic-bezier(0.16, 1, 0.3, 1)",
        fill: "backwards",
      });
    } else {
      answer.animate({ opacity: [1, 0] }, { duration: 160, easing: "ease-out", fill: "forwards" });
    }
  });
}
document.querySelector(".faq").classList.add("is-drawn");

// The note about ads: the same kind of card, with its mark on top.
{
  const notice = document.querySelector(".notice");
  const layers = cardLayers();
  const sign = notice.querySelector(".notice-mark");
  notice.append(layers.shape, layers.line);
  keepDrawn(notice, () => {
    const box = notice.getBoundingClientRect();
    const seen = sign.getBoundingClientRect();
    drawCard(layers, box, box, {
      x: seen.left + seen.width / 2,
      y: seen.top + seen.height / 2,
      radius: seen.width / 2 + parseFloat(getComputedStyle(notice).getPropertyValue("--mark-gap")),
      lip: seen.width / 4,
    }, true);
  });
  notice.classList.add("is-drawn");
}

// Buttons and menu links shrink a little when pressed. The coffee cup tips.
const scaleOf = (element) => new DOMMatrixReadOnly(getComputedStyle(element).transform).a;
for (const control of document.querySelectorAll(".pill, .nav-links a, .copy, .book-turn")) {
  const still = () => reduceMotion.matches || control.getAttribute("aria-disabled") === "true";
  const cup = control.querySelector(".cup");
  const tip = () => cup?.animate([
    { transform: "rotate(0)" },
    { transform: "rotate(-14deg)", offset: 0.3 },
    { transform: "rotate(5deg)", offset: 0.65 },
    { transform: "rotate(0)" },
  ], { duration: 650, easing: "ease-out" });
  let hold = null;
  control.addEventListener("pointerdown", (event) => {
    if (still() || event.button !== 0) return;
    const from = scaleOf(control);
    hold?.cancel();
    hold = control.animate([{ transform: `scale(${from})` }, { transform: "scale(0.95)" }], {
      duration: 110,
      easing: "ease-out",
      fill: "forwards",
    });
    tip();
  });
  const release = () => {
    if (!hold) return;
    const from = scaleOf(control);
    hold.cancel();
    hold = null;
    control.animate([
      { transform: `scale(${from})` },
      { transform: "scale(1.02)", offset: 0.5 },
      { transform: "scale(1)" },
    ], { duration: 420, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
  };
  for (const type of ["pointerup", "pointerleave", "pointercancel"]) control.addEventListener(type, release);
  control.addEventListener("click", (event) => {
    if (event.detail !== 0 || still()) return;
    control.animate([
      { transform: "scale(1)" },
      { transform: "scale(0.95)", offset: 0.3 },
      { transform: "scale(1.02)", offset: 0.65 },
      { transform: "scale(1)" },
    ], { duration: 450, easing: "ease-out" });
    tip();
  });
}

for (const picture of document.querySelectorAll(".book-page img")) {
  const there = () => picture.classList.add("is-there");
  if (picture.complete && picture.naturalWidth) there();
  else picture.addEventListener("load", there, { once: true });
}

// The light on the edge of the app icon, which follows the mouse. It is drawn on a canvas over the picture.
const GLASS_EDGE = 10;
// From the edge inward: how much darker the glass is, and how much light it gets.
const GLASS_UNLIT = [-15, -11, -3];
const GLASS_LIGHT = [0.72, 0.44, 0.21, 0.09, 0.06, 0.045, 0.03, 0.02, 0.01];
// How strong the light is, by its angle in degrees.
const GLASS_AROUND = [[0, 1], [15, 0.86], [30, 0.63], [45, 0.33], [60, 0.09], [75, 0], [105, 0], [120, 0.03],
  [135, 0.28], [150, 0.47], [165, 0.62], [180, 0.69]];
const along = (values, depth) => {
  const at = Math.floor(depth);
  return (values[at] ?? 0) * (at + 1 - depth) + (values[at + 1] ?? 0) * (depth - at);
};
const sheet = (size) => Object.assign(document.createElement("canvas"), { width: size, height: size });
const glassLayers = (picture) => {
  const size = picture.naturalWidth;
  const drawn = sheet(size).getContext("2d");
  drawn.drawImage(picture, 0, 0, size, size);
  const { data } = drawn.getImageData(0, 0, size, size);
  // How far each pixel is from the edge, in thirds of a pixel.
  const depth = new Float32Array(size * size);
  for (let i = 0; i < depth.length; i += 1) depth[i] = data[i * 4 + 3] < 128 ? 0 : 3 * (GLASS_EDGE + 3);
  const at = (x, y) => (x < 0 || y < 0 || x >= size || y >= size ? 0 : depth[y * size + x]);
  const nearer = (x, y, toward) => {
    const i = y * size + x;
    if (!depth[i]) return;
    depth[i] = Math.min(depth[i], at(x - toward, y) + 3, at(x, y - toward) + 3, at(x - 1, y - toward) + 4,
      at(x + 1, y - toward) + 4);
  };
  for (let y = 0; y < size; y += 1) for (let x = 0; x < size; x += 1) nearer(x, y, 1);
  for (let y = size - 1; y >= 0; y -= 1) for (let x = size - 1; x >= 0; x -= 1) nearer(x, y, -1);
  const [unlit, light] = [0, 1].map(() => drawn.createImageData(size, size));
  const middle = size / 2;
  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      const i = y * size + x;
      const deep = depth[i] / 3 - 1;
      if (!depth[i] || deep >= GLASS_EDGE) continue;
      // The color just past the light, toward the middle.
      const step = (GLASS_EDGE + 2 - deep) / Math.hypot(middle - x, middle - y);
      const beside = (Math.round(y + (middle - y) * step) * size + Math.round(x + (middle - x) * step)) * 4;
      for (let channel = 0; channel < 3; channel += 1) {
        unlit.data[i * 4 + channel] = data[beside + channel] + along(GLASS_UNLIT, deep);
        light.data[i * 4 + channel] = 255;
      }
      unlit.data[i * 4 + 3] = 255 * Math.min(1, (GLASS_EDGE - deep) / 2);
      light.data[i * 4 + 3] = 255 * along(GLASS_LIGHT, deep);
    }
  }
  // Also fills the two pixels outside the edge, where the picture is half transparent.
  for (let pass = 0; pass < 2; pass += 1) {
    const from = [unlit, light].map((layer) => layer.data.slice());
    for (let y = 0; y < size; y += 1) {
      for (let x = 0; x < size; x += 1) {
        const i = (y * size + x) * 4;
        if (from[0][i + 3]) continue;
        const lender = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, 1], [1, -1], [-1, -1]]
          .map(([dx, dy]) => (x + dx < 0 || y + dy < 0 || x + dx >= size || y + dy >= size ? -1
            : ((y + dy) * size + x + dx) * 4))
          .find((other) => other >= 0 && from[0][other + 3] === 255 && depth[other / 4] / 3 - 1 < 2);
        if (lender === undefined) continue;
        [unlit, light].forEach((layer, which) => layer.data.set(from[which].subarray(lender, lender + 4), i));
      }
    }
  }
  return [unlit, light].map((layer) => {
    const canvas = sheet(size);
    canvas.getContext("2d").putImageData(layer, 0, 0);
    return canvas;
  });
};
const stayingPointer = matchMedia("(hover: hover) and (pointer: fine)");
// How fast the light moves and fades.
const LIGHT_FOLLOWS = 4.5;
const LIGHT_RETURNS = 3;
const LAYERS_COME = 5;
const LAYERS_GO = 3.5;
for (const icon of document.querySelectorAll(".hero-icon")) {
  if (!("createConicGradient" in CanvasRenderingContext2D.prototype)) continue;
  const picture = icon.querySelector("img");
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-hidden", "true");
  let layers = null;
  let lit = null;
  let over = false;
  const light = { at: 0, speed: 0, target: 0, pull: LIGHT_RETURNS };
  const shown = { at: 0, speed: 0, target: 0, pull: LAYERS_GO };
  let frame = 0;
  let last = 0;
  const draw = () => {
    const size = canvas.width;
    const pen = canvas.getContext("2d");
    pen.imageSmoothingQuality = "high";
    pen.globalAlpha = 1;
    pen.globalCompositeOperation = "copy";
    pen.drawImage(picture, 0, 0, size, size);
    // Only where the icon has pixels.
    pen.globalCompositeOperation = "source-atop";
    pen.globalAlpha = Math.min(1, Math.max(0, shown.at));
    pen.drawImage(layers[0], 0, 0, size, size);
    const beam = lit.getContext("2d");
    const around = beam.createConicGradient(((light.at - 90) * Math.PI) / 180, size / 2, size / 2);
    for (const [degrees, strength] of GLASS_AROUND) {
      around.addColorStop(degrees / 360, `rgba(255, 255, 255, ${strength})`);
      if (degrees && degrees < 180) around.addColorStop(1 - degrees / 360, `rgba(255, 255, 255, ${strength})`);
    }
    around.addColorStop(1, "rgba(255, 255, 255, 1)");
    beam.imageSmoothingQuality = "high";
    beam.globalCompositeOperation = "copy";
    beam.fillStyle = around;
    beam.fillRect(0, 0, size, size);
    beam.globalCompositeOperation = "destination-in";
    beam.drawImage(layers[1], 0, 0, size, size);
    pen.drawImage(lit, 0, 0);
  };
  const run = () => {
    const step = (now) => {
      const dt = Math.min(0.05, Math.max(0, (now - last) / 1000));
      last = now;
      let moving = false;
      for (const [spring, near, slow] of [[light, 0.05, 1], [shown, 0.004, 0.02]]) {
        [spring.at, spring.speed] = springToward(spring.at, spring.speed, spring.target, spring.pull, dt);
        if (Math.abs(spring.at - spring.target) > near || Math.abs(spring.speed) > slow) moving = true;
        else Object.assign(spring, { at: spring.target, speed: 0 });
      }
      if (!shown.target && !shown.at) {
        moving = false;
        Object.assign(light, { at: light.target, speed: 0 });
        icon.classList.remove("is-lit");
      }
      draw();
      frame = moving ? requestAnimationFrame(step) : 0;
    };
    if (frame) return;
    last = performance.now();
    frame = requestAnimationFrame(step);
  };
  // The light takes the shorter way around.
  const turn = (to, pull) => {
    light.target = light.at + ((((to - light.at) % 360) + 540) % 360) - 180;
    light.pull = pull;
    run();
  };
  const follow = (event) => {
    const box = icon.getBoundingClientRect();
    const right = (event.clientX - box.left) / box.width - 0.5;
    const up = 0.5 - (event.clientY - box.top) / box.height;
    // Too close to the middle, the light would jump around.
    if (Math.hypot(right, up) < 0.15) return;
    turn((Math.atan2(right, up) * 180) / Math.PI, LIGHT_FOLLOWS);
  };
  icon.addEventListener("pointerenter", async (event) => {
    if (event.pointerType !== "mouse" || !stayingPointer.matches || reduceMotion.matches) return;
    over = true;
    if (!layers) {
      await picture.decode();
      layers ??= glassLayers(picture);
      icon.append(canvas);
    }
    if (!over) return;
    // As many pixels as the screen has, so it stays sharp.
    const size = Math.round(icon.getBoundingClientRect().width * devicePixelRatio);
    if (!lit || canvas.width !== size) {
      canvas.width = canvas.height = size;
      lit = sheet(size);
    }
    Object.assign(shown, { target: 1, pull: LAYERS_COME });
    draw();
    icon.classList.add("is-lit");
    follow(event);
    run();
  });
  icon.addEventListener("pointermove", (event) => {
    if (over && icon.classList.contains("is-lit")) follow(event);
  });
  icon.addEventListener("pointerleave", () => {
    over = false;
    if (!icon.classList.contains("is-lit")) return;
    Object.assign(shown, { target: 0, pull: LAYERS_GO });
    turn(0, LIGHT_RETURNS);
  });
}

document.querySelectorAll("[data-download]").forEach((link) => {
  link.addEventListener("click", () => document.dispatchEvent(new CustomEvent("petunia:cheer")));
});

// The latest release, from GitHub. Without an answer, the page keeps what it says.
const REPOSITORY = "https://api.github.com/repos/TuguiDragos/Petunia";
const ask = (address) => fetch(address, { headers: { Accept: "application/vnd.github+json" }, priority: "low" })
  .then((response) => (response.ok ? response.json() : Promise.reject(response.status)));
const buildOf = (tag) => fetch(`https://raw.githubusercontent.com/TuguiDragos/Petunia/${tag}/Info.plist`, { priority: "low" })
  .then((response) => (response.ok ? response.text() : Promise.reject(response.status)))
  .then((list) => list.match(/CFBundleVersion<\/key>\s*<string>([\d.]+)</)?.[1]);
ask(`${REPOSITORY}/releases/latest`).then(async (release) => {
  const from = "https://github.com/TuguiDragos/Petunia/releases/download/";
  const image = release.assets.find((asset) => /\.dmg$/i.test(asset.name) && asset.browser_download_url.startsWith(from));
  const version = release.tag_name.match(/^v(\d+\.\d+\.\d+)$/)?.[1];
  if (!image || !version) return;
  for (const link of document.querySelectorAll("[data-download]")) link.href = image.browser_download_url;
  for (const note of document.querySelectorAll("[data-release]")) {
    note.firstElementChild.textContent = `Version ${version}`;
    note.lastElementChild.textContent = `${(image.size / 1e6).toFixed(1)} MB`;
  }
  const shown = document.querySelector("[data-build]");
  if (shown.textContent.startsWith(`${version} (`)) return;
  shown.textContent = version;
  const build = await buildOf(release.tag_name);
  if (build) shown.textContent = `${version} (${build})`;
}).catch(() => {});

// The stars show only from 100 up.
const ENOUGH_STARS = 100;
ask(REPOSITORY).then(({ stargazers_count: stars }) => {
  if (!(stars >= ENOUGH_STARS)) return;
  for (const count of document.querySelectorAll("[data-stars]")) {
    count.lastElementChild.textContent = stars < 1000 ? stars : `${Math.floor(stars / 100) / 10}k`;
    count.hidden = false;
    count.closest("a").setAttribute("aria-label", `GitHub, ${stars.toLocaleString("en")} stars`);
  }
}).catch(() => {});
