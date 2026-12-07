var summary = luma.getProjectSummary();
luma.log("Running Batch Watermark on project: " + summary.name);
luma.addTextLayer("Plugin Watermark", "© " + summary.name + " · Made with LumaForge");
luma.addEffectToTopLayer("dropShadow");
luma.log("Watermark layer & dropShadow added.");
"ok";
