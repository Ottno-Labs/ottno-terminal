const controls = document.querySelector(".gallery-controls");
const buttons = [...controls.querySelectorAll("button")];
const figures = buttons.map((button) =>
  document.getElementById(button.getAttribute("aria-controls")),
);

function showFigure(selected) {
  buttons.forEach((button, index) => {
    button.setAttribute("aria-pressed", String(index === selected));
    figures[index].hidden = index !== selected;
  });
}

buttons.forEach((button, index) => {
  button.addEventListener("click", () => showFigure(index));
});

showFigure(0);
controls.hidden = false;
