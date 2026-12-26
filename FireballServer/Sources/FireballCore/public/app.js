"use strict";

async function showVersion() {
  const response = await fetch("/api/hello");
  const hello = await response.json();
  document.getElementById("version").textContent = `Version ${hello.fireball}`;
}

showVersion();
