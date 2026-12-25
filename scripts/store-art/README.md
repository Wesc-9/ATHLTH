# App Store pictures

Makes the finished App Store pictures from the app pictures in `store-screenshots/`.

1. `opp.py <image set> …` enlarges the app's own photos and cuts out the people (torch, onnxruntime; needs `w/x4v3.pth` from xinntao/Real-ESRGAN v0.2.5.0 and `w/isnet.onnx` from danielgatis/rembg v0.0.0).
2. `phone.py` draws the iPhone or iPad with Blender (`bpy` 5.0.1 on Python 3.11 in `bl/`).
3. `iphone.py nb|en [1,2,3]` and `ipad.py nb|en [1]` put photo, device, app picture and headline together in `ferdig/`.

Sizes asked for by Apple: iPhone 1320 × 2868, iPad 2064 × 2752, Apple Watch 416 × 496, no transparency.
The fonts are Source Serif 4 and Inter from the npm packages `@fontsource-variable/*`, unpacked one folder up.
