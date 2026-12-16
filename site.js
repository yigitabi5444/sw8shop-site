// The button appears only if it can work. Without this script the command is plain text to select.
for (const box of document.querySelectorAll(".command")) {
  const code = box.querySelector("code");
  const button = Object.assign(document.createElement("button"), { type: "button", textContent: "Copy" });
  button.setAttribute("aria-live", "polite");
  button.onclick = async () => {
    let copied = false;
    try {
      await navigator.clipboard.writeText(code.textContent);
      copied = true;
    } catch {
      // Without HTTPS there is no clipboard object. Select the text, then the old command or Cmd+C works.
      getSelection().selectAllChildren(code);
      copied = document.execCommand("copy");
    }
    button.textContent = copied ? "Copied" : "Press Cmd+C";
    setTimeout(() => { button.textContent = "Copy"; }, 2000);
  };
  box.append(button);
}
