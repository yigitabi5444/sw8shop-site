// Without this script, each screenshot link opens its image.
const dialog = document.querySelector('dialog');
const large = dialog.querySelector('img');
for (const shot of document.querySelectorAll('.shot')) {
  shot.addEventListener('click', (event) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    const image = shot.querySelector('img');
    large.src = image.src;
    large.alt = image.alt;
    dialog.showModal();
  });
}
