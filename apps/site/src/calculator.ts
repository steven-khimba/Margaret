const observer = new IntersectionObserver(
  (entries) =>
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add("shown");
        observer.unobserve(entry.target);
      }
    }),
  { threshold: 0.12 },
);
document
  .querySelectorAll(
    ".how article,.roadmap > div,.questions details,.closing > div",
  )
  .forEach((element) => {
    element.classList.add("reveal");
    observer.observe(element);
  });
const form = document.querySelector<HTMLFormElement>("#calculator");
const total = document.querySelector("#total");
const result = document.querySelector("#result");
if (!form || !total || !result) {
  throw new Error("Calculator elements are missing.");
}
form.addEventListener("submit", (event) => {
  event.preventDefault();
  const data = new FormData(form);
  const value =
    Number(data.get("days")) * Math.round(Number(data.get("rate")) * 100);
  total.textContent = new Intl.NumberFormat("en-IE", {
    style: "currency",
    currency: "EUR",
  }).format(value / 100);
  result.textContent = "Subtotal updated. Ready for the contractor to review.";
});
