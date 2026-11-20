"use strict";

document.documentElement.classList.add("js");

const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

// Reveal sections as they enter the viewport.
const revealed = document.querySelectorAll(".reveal");
if ("IntersectionObserver" in window && !reduceMotion) {
  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      entry.target.classList.add("in");
      observer.unobserve(entry.target);
    }
  }, { rootMargin: "0px 0px -8% 0px", threshold: 0.12 });
  revealed.forEach((element) => observer.observe(element));
} else {
  revealed.forEach((element) => element.classList.add("in"));
}

// Frosted navigation once the hero scrolls away.
const nav = document.querySelector(".nav");
const updateNav = () => nav.classList.toggle("scrolled", window.scrollY > 24);
window.addEventListener("scroll", updateNav, { passive: true });
updateNav();

// The hero light gently follows the pointer.
const hero = document.querySelector(".hero");
if (!reduceMotion && window.matchMedia("(pointer: fine)").matches) {
  let frame = 0;
  hero.addEventListener("pointermove", (event) => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => {
      const box = hero.getBoundingClientRect();
      document.documentElement.style.setProperty("--mx", `${((event.clientX - box.left) / box.width) * 100}%`);
      document.documentElement.style.setProperty("--my", `${((event.clientY - box.top) / box.height) * 100}%`);
    });
  });
}
