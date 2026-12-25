import SwiftUI
import SceneKit

final class CameraRig3D {
    let scene = SCNScene()
    let rootNode = SCNNode()        // bobs vertically and rotates
    let modelNode = SCNNode()       // all camera parts

    // Materials by part
    let bodyMat = SCNMaterial()
    let topMat = SCNMaterial()
    let lensMat = SCNMaterial()
    let buttonsMat = SCNMaterial()
    let dialMat = SCNMaterial()
    let flashMat = SCNMaterial()
    let shutterMat = SCNMaterial()

    private let keyLightNode = SCNNode()
    private let fillLightNode = SCNNode()
    private let rimLightNode = SCNNode()
    private let ambientNode = SCNNode()
    private let stickerNode = SCNNode()
    private let stickerMat = SCNMaterial()

    private let knurlImage: UIImage
    private let apertureImage: UIImage

    var targetYaw: Float = -0.28
    var targetPitch: Float = 0.16
    var targetScale: Float = 1.0
    var currentYaw: Float = -0.28
    var currentPitch: Float = 0.16
    var currentScale: Float = 1.0
    var isUserDragging = false
    var motionService: MotionService?

    init() {
        knurlImage = Self.makeKnurlTexture()
        apertureImage = Self.makeApertureTexture()

        scene.background.contents = UIColor.clear
        rootNode.addChildNode(modelNode)
        scene.rootNode.addChildNode(rootNode)

        for mat in [bodyMat, topMat, lensMat, buttonsMat, dialMat, flashMat, shutterMat] {
            mat.lightingModel = .physicallyBased
            mat.roughness.contents = NSNumber(value: 0.42)
            mat.metalness.contents = NSNumber(value: 0.04)
            mat.specular.contents = UIColor.white
        }

        // Build geometry
        // 1. Main body
        let bodyBox = SCNBox(width: 6.5, height: 4.15, length: 2.75, chamferRadius: 0.46)
        bodyBox.chamferSegmentCount = 6
        bodyBox.materials = [bodyMat]
        let bodyNode = SCNNode(geometry: bodyBox)
        modelNode.addChildNode(bodyNode)

        // 2. Top plate
        let topBox = SCNBox(width: 6.15, height: 0.86, length: 2.55, chamferRadius: 0.28)
        topBox.chamferSegmentCount = 5
        topBox.materials = [topMat]
        let topNode = SCNNode(geometry: topBox)
        topNode.position = SCNVector3(0, 2.28, 0)
        modelNode.addChildNode(topNode)

        // Viewfinder window on front of top plate
        let vfFrame = SCNBox(width: 1.12, height: 0.78, length: 0.12, chamferRadius: 0.15)
        vfFrame.materials = [silverMat()]
        let vfFrameNode = SCNNode(geometry: vfFrame)
        vfFrameNode.position = SCNVector3(-2.0, 2.28, 1.28)
        modelNode.addChildNode(vfFrameNode)

        let glassMat = glossyGlassMat(baseColor: UIColor(red: 0.05, green: 0.09, blue: 0.14, alpha: 1))
        let vfGlass = SCNBox(width: 0.88, height: 0.56, length: 0.06, chamferRadius: 0.11)
        vfGlass.materials = [glassMat]
        let vfGlassNode = SCNNode(geometry: vfGlass)
        vfGlassNode.position = SCNVector3(-2.0, 2.28, 1.34)
        modelNode.addChildNode(vfGlassNode)

        // Tiny rangefinder dot next to viewfinder
        let rf = SCNCylinder(radius: 0.12, height: 0.08)
        rf.materials = [glassMat]
        let rfNode = SCNNode(geometry: rf)
        rfNode.eulerAngles.x = .pi / 2
        rfNode.position = SCNVector3(-1.24, 2.28, 1.30)
        modelNode.addChildNode(rfNode)

        // Flash window on top right
        let flashBox = SCNBox(width: 0.86, height: 0.66, length: 0.12, chamferRadius: 0.12)
        flashBox.materials = [flashMat]
        let flashNode = SCNNode(geometry: flashBox)
        flashNode.position = SCNVector3(2.1, 2.28, 1.28)
        modelNode.addChildNode(flashNode)

        // 3. Lens barrel stack (cylinders along Z)
        let barrelMat = matteBlackMat()
        let baseRing = SCNCylinder(radius: 1.62, height: 0.34)
        baseRing.materials = [barrelMat]
        let baseRingNode = SCNNode(geometry: baseRing)
        baseRingNode.eulerAngles.x = .pi / 2
        baseRingNode.position = SCNVector3(0, -0.22, 1.48)
        modelNode.addChildNode(baseRingNode)

        // Knurled zoom/focus ring (uses dial material with knurl wrap)
        let knurlMat = SCNMaterial()
        knurlMat.lightingModel = .physicallyBased
        knurlMat.roughness.contents = NSNumber(value: 0.55)
        knurlMat.metalness.contents = NSNumber(value: 0.18)
        knurlMat.diffuse.contents = knurlImage
        knurlMat.multiply.contents = UIColor.white
        let knurlCyl = SCNCylinder(radius: 1.73, height: 0.36)
        knurlCyl.materials = [knurlMat]
        let knurlNode = SCNNode(geometry: knurlCyl)
        knurlNode.eulerAngles.x = .pi / 2
        knurlNode.position = SCNVector3(0, -0.22, 1.72)
        modelNode.addChildNode(knurlNode)

        // Outer lens colored ring
        let lensRing = SCNCylinder(radius: 1.70, height: 0.22)
        lensRing.materials = [lensMat]
        let lensRingNode = SCNNode(geometry: lensRing)
        lensRingNode.eulerAngles.x = .pi / 2
        lensRingNode.position = SCNVector3(0, -0.22, 1.99)
        modelNode.addChildNode(lensRingNode)

        // Lens decorative screws on ring
        for i in 0..<6 {
            let a = Float(i) * (.pi * 2 / 6) + 0.5
            let dot = SCNSphere(radius: 0.05)
            dot.materials = [matteBlackMat()]
            let dotNode = SCNNode(geometry: dot)
            dotNode.position = SCNVector3(1.53 * cos(a), -0.22 + 1.53 * sin(a), 2.115)
            modelNode.addChildNode(dotNode)
        }

        // Inner bevel ring
        let innerRing = SCNCylinder(radius: 1.40, height: 0.16)
        innerRing.materials = [matteBlackMat()]
        let innerRingNode = SCNNode(geometry: innerRing)
        innerRingNode.eulerAngles.x = .pi / 2
        innerRingNode.position = SCNVector3(0, -0.22, 2.10)
        modelNode.addChildNode(innerRingNode)

        // Optical glass dome
        let dome = SCNSphere(radius: 1.22)
        dome.segmentCount = 48
        let domeMat = SCNMaterial()
        domeMat.lightingModel = .physicallyBased
        domeMat.diffuse.contents = UIColor(red: 0.025, green: 0.055, blue: 0.13, alpha: 1)
        domeMat.roughness.contents = NSNumber(value: 0.06)
        domeMat.metalness.contents = NSNumber(value: 0.45)
        domeMat.specular.contents = UIColor.white
        domeMat.emission.contents = UIColor(red: 0.01, green: 0.03, blue: 0.08, alpha: 1)
        dome.materials = [domeMat]
        let domeNode = SCNNode(geometry: dome)
        domeNode.scale = SCNVector3(1, 1, 0.42)
        domeNode.position = SCNVector3(0, -0.22, 2.06)
        modelNode.addChildNode(domeNode)

        // Aperture blades texture inside glass (slightly forward so visible on surface via alpha)
        let apMat = SCNMaterial()
        apMat.diffuse.contents = apertureImage
        apMat.transparent.contents = apertureImage
        apMat.lightingModel = .constant
        let apPlane = SCNPlane(width: 1.65, height: 1.65)
        apPlane.materials = [apMat]
        let apNode = SCNNode(geometry: apPlane)
        apNode.position = SCNVector3(0, -0.22, 2.36)
        modelNode.addChildNode(apNode)

        // Specular catchlight dot on upper-left glass
        let catchSphere = SCNSphere(radius: 0.14)
        let catchMat = SCNMaterial()
        catchMat.lightingModel = .constant
        catchMat.emission.contents = UIColor(red: 1.0, green: 0.94, blue: 0.65, alpha: 0.92)
        catchMat.transparent.contents = catchMat.emission.contents
        catchSphere.materials = [catchMat]
        let catchNode = SCNNode(geometry: catchSphere)
        catchNode.scale = SCNVector3(1, 1, 0.4)
        catchNode.position = SCNVector3(-0.42, 0.28, 2.41)
        modelNode.addChildNode(catchNode)

        // Red accent index dot (generic camera accent)
        let redDot = SCNSphere(radius: 0.095)
        let redMat = SCNMaterial()
        redMat.lightingModel = .physicallyBased
        redMat.diffuse.contents = UIColor(red: 0.88, green: 0.16, blue: 0.14, alpha: 1)
        redMat.emission.contents = UIColor(red: 0.25, green: 0.02, blue: 0.02, alpha: 1)
        redDot.materials = [redMat]
        let redDotNode = SCNNode(geometry: redDot)
        redDotNode.position = SCNVector3(-1.42, 0.88, 1.38)
        modelNode.addChildNode(redDotNode)

        // 4. Top buttons & shutter & left dial
        // Left top dial
        let leftDial = SCNCylinder(radius: 0.68, height: 0.34)
        leftDial.materials = [dialMat]
        let leftDialNode = SCNNode(geometry: leftDial)
        leftDialNode.position = SCNVector3(-2.25, 2.86, -0.42)
        modelNode.addChildNode(leftDialNode)

        let leftCap = SCNCylinder(radius: 0.50, height: 0.06)
        leftCap.materials = [silverMat()]
        let leftCapNode = SCNNode(geometry: leftCap)
        leftCapNode.position = SCNVector3(-2.25, 3.06, -0.42)
        modelNode.addChildNode(leftCapNode)

        // Shutter button on right top
        let shCollar = SCNCylinder(radius: 0.58, height: 0.10)
        shCollar.materials = [matteBlackMat()]
        let shCollarNode = SCNNode(geometry: shCollar)
        shCollarNode.position = SCNVector3(2.15, 2.73, 0.42)
        modelNode.addChildNode(shCollarNode)

        let shButton = SCNCylinder(radius: 0.43, height: 0.24)
        shButton.materials = [shutterMat]
        let shButtonNode = SCNNode(geometry: shButton)
        shButtonNode.position = SCNVector3(2.15, 2.86, 0.42)
        modelNode.addChildNode(shButtonNode)

        // Two small buttons (buttonsMat)
        for bx in [-1.12, -0.56] {
            let b = SCNCylinder(radius: 0.22, height: 0.16)
            b.materials = [buttonsMat]
            let bNode = SCNNode(geometry: b)
            bNode.position = SCNVector3(bx, 2.78, 0.55)
            modelNode.addChildNode(bNode)
        }

        // Side buttons on body front-left (buttonsMat)
        let frontBtn = SCNBox(width: 0.42, height: 0.66, length: 0.16, chamferRadius: 0.10)
        frontBtn.materials = [buttonsMat]
        let frontBtnNode = SCNNode(geometry: frontBtn)
        frontBtnNode.position = SCNVector3(-2.75, -1.15, 1.36)
        modelNode.addChildNode(frontBtnNode)

        // Strap lugs on body sides
        for sx in [-3.34, 3.34] {
            let lug = SCNBox(width: 0.24, height: 0.64, length: 0.62, chamferRadius: 0.09)
            lug.materials = [buttonsMat]
            let lugNode = SCNNode(geometry: lug)
            lugNode.position = SCNVector3(sx, 1.1, 0)
            modelNode.addChildNode(lugNode)
        }

        // Sticker decal plane on front lower-left (clear of lens)
        stickerMat.diffuse.contents = Self.makeStickerImage(index: 0)
        stickerMat.lightingModel = .physicallyBased
        stickerMat.roughness.contents = NSNumber(value: 0.5)
        let stickerPlane = SCNPlane(width: 1.02, height: 1.02)
        stickerPlane.materials = [stickerMat]
        stickerNode.geometry = stickerPlane
        stickerNode.position = SCNVector3(-2.3, -1.12, 1.386)
        modelNode.addChildNode(stickerNode)

        // Lights
        setupLights()

        // Floor shadow catcher (uses shadowOnly material)
        let floor = SCNPlane(width: 26, height: 22)
        let floorMat = SCNMaterial()
        floorMat.lightingModel = .shadowOnly
        floor.materials = [floorMat]
        let floorNode = SCNNode(geometry: floor)
        floorNode.eulerAngles.x = -.pi / 2
        floorNode.position = SCNVector3(0, -3.45, 0)
        scene.rootNode.addChildNode(floorNode)

        // Camera node
        let cam = SCNCamera()
        cam.fieldOfView = 34
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.position = SCNVector3(0, 2.4, 15.6)
        camNode.look(at: SCNVector3(0, -0.05, 0))
        scene.rootNode.addChildNode(camNode)
    }

    private func setupLights() {
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1150
        key.color = UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 1)
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowRadius = 9
        key.shadowColor = UIColor.black.withAlphaComponent(0.55)
        key.orthographicScale = 7.0
        key.zNear = 1
        key.zFar = 40
        keyLightNode.light = key
        scene.rootNode.addChildNode(keyLightNode)

        let fill = SCNLight()
        fill.type = .omni
        fill.intensity = 240
        fill.color = UIColor(red: 0.78, green: 0.88, blue: 1.0, alpha: 1)
        fillLightNode.light = fill
        fillLightNode.position = SCNVector3(-8, 3, 9)
        scene.rootNode.addChildNode(fillLightNode)

        let rim = SCNLight()
        rim.type = .omni
        rim.intensity = 180
        rim.color = UIColor.white
        rimLightNode.light = rim
        rimLightNode.position = SCNVector3(7, 6, -6)
        scene.rootNode.addChildNode(rimLightNode)

        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 190
        amb.color = UIColor(white: 1.0, alpha: 1)
        ambientNode.light = amb
        scene.rootNode.addChildNode(ambientNode)
    }

    func applyColorway(_ cw: Colorway) {
        bodyMat.diffuse.contents = cw.body.uiColor
        bodyMat.roughness.contents = NSNumber(value: 0.48)

        topMat.diffuse.contents = cw.top.uiColor
        topMat.roughness.contents = NSNumber(value: 0.38)

        lensMat.diffuse.contents = cw.lens.uiColor
        lensMat.metalness.contents = NSNumber(value: 0.25)
        lensMat.roughness.contents = NSNumber(value: 0.30)

        buttonsMat.diffuse.contents = cw.buttons.uiColor
        dialMat.diffuse.contents = cw.dial.uiColor

        flashMat.diffuse.contents = cw.flash.uiColor
        flashMat.emission.contents = cw.flash.uiColor.withAlphaComponent(0.22)

        shutterMat.diffuse.contents = cw.shutter.uiColor

        if cw.stickerIndex >= 0 {
            stickerNode.isHidden = (cw.stickerIndex == 0)
            stickerMat.diffuse.contents = Self.makeStickerImage(index: cw.stickerIndex)
            stickerMat.transparent.contents = Self.makeStickerImage(index: cw.stickerIndex)
        }
    }

    func tick(time: TimeInterval) {
        currentYaw += (targetYaw - currentYaw) * 0.12
        currentPitch += (targetPitch - currentPitch) * 0.12
        currentScale += (targetScale - currentScale) * 0.12

        let autoSway = isUserDragging ? 0 : Float(sin(time * 0.55) * 0.16)
        var gyroYaw: Float = 0, gyroPitch: Float = 0
        if let m = motionService {
            gyroYaw = Float(m.tiltX * 0.22)
            gyroPitch = Float(m.tiltY * 0.10)
            // Dynamic key light position from roll/tilt
            let lx = m.dynamicLightingEnabled ? Float(m.lightX * 10.0) : -4.0
            let ly = m.dynamicLightingEnabled ? Float(7.0 - m.lightY * 4.0) : 9.0
            keyLightNode.position = SCNVector3(lx, ly, 11)
            keyLightNode.look(at: SCNVector3(0, 0, 0))
        }

        modelNode.eulerAngles = SCNVector3(currentPitch + gyroPitch, currentYaw + autoSway + gyroYaw, 0)
        let bob = Float(sin(time * 1.5) * 0.07)
        modelNode.position = SCNVector3(0, bob, 0)
        rootNode.scale = SCNVector3(currentScale, currentScale, currentScale)
    }

    private func matteBlackMat() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.09, alpha: 1)
        m.roughness.contents = NSNumber(value: 0.62)
        m.metalness.contents = NSNumber(value: 0.08)
        return m
    }

    private func silverMat() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.78, alpha: 1)
        m.roughness.contents = NSNumber(value: 0.25)
        m.metalness.contents = NSNumber(value: 0.85)
        return m
    }

    private func glossyGlassMat(baseColor: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = baseColor
        m.roughness.contents = NSNumber(value: 0.06)
        m.metalness.contents = NSNumber(value: 0.35)
        m.specular.contents = UIColor.white
        return m
    }

    // MARK: - Procedural textures
    static func makeKnurlTexture() -> UIImage {
        let size = CGSize(width: 256, height: 64)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(white: 0.72, alpha: 1).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            for i in 0..<48 {
                let x = CGFloat(i) * (size.width / 48)
                cg.setFillColor(UIColor(white: 0.22, alpha: 1).cgColor)
                cg.fill(CGRect(x: x, y: 0, width: size.width / 48 * 0.48, height: size.height))
                cg.setFillColor(UIColor(white: 0.95, alpha: 1).cgColor)
                cg.fill(CGRect(x: x + size.width / 48 * 0.55, y: 0, width: 1.4, height: size.height))
            }
        }
    }

    static func makeApertureTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Clear background outside dark inner lens circle (alpha)
            cg.clear(CGRect(origin: .zero, size: size))
            let center = CGPoint(x: 128, y: 128)

            // Dark inner cavity
            cg.setFillColor(UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 0.85).cgColor)
            cg.fillEllipse(in: CGRect(x: 16, y: 16, width: 224, height: 224))

            // Aperture blades ring (7-blade heptagon)
            var pts: [CGPoint] = []
            for i in 0..<7 {
                let a = CGFloat(i) * (2 * .pi / 7) - .pi / 2
                pts.append(CGPoint(x: 128 + cos(a) * 52, y: 128 + sin(a) * 52))
            }
            let path = UIBezierPath()
            path.move(to: pts[0])
            for p in pts.dropFirst() { path.addLine(to: p) }
            path.close()
            cg.setFillColor(UIColor(red: 0.01, green: 0.015, blue: 0.03, alpha: 0.95).cgColor)
            path.fill()

            // Blade separators subtle
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.08).cgColor)
            cg.setLineWidth(2)
            for i in 0..<7 {
                let a = CGFloat(i) * (2 * .pi / 7) - .pi / 2
                cg.move(to: pts[i])
                cg.addLine(to: CGPoint(x: 128 + cos(a + 0.28) * 112, y: 128 + sin(a + 0.28) * 112))
            }
            cg.strokePath()
            _ = center
        }
    }

    static func makeStickerImage(index: Int) -> UIImage {
        let size = CGSize(width: 200, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.clear(CGRect(origin: .zero, size: size))
            switch index {
            case 1: // Hand-drawn star
                let path = UIBezierPath()
                for i in 0..<10 {
                    let r: CGFloat = i % 2 == 0 ? 78 : 34
                    let a = CGFloat(i) * (.pi / 5) - .pi / 2
                    let p = CGPoint(x: 100 + cos(a) * r, y: 100 + sin(a) * r)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.close()
                UIColor(hex: "#FFD64A").setFill()
                path.fill()
                UIColor.white.setStroke()
                path.lineWidth = 9
                path.lineJoinStyle = .round
                path.stroke()
            case 2: // Lightning
                let p = UIBezierPath()
                p.move(to: CGPoint(x: 116, y: 18))
                p.addLine(to: CGPoint(x: 52, y: 112))
                p.addLine(to: CGPoint(x: 98, y: 112))
                p.addLine(to: CGPoint(x: 80, y: 182))
                p.addLine(to: CGPoint(x: 150, y: 84))
                p.addLine(to: CGPoint(x: 104, y: 84))
                p.close()
                UIColor(hex: "#FFD64A").setFill()
                p.fill()
                UIColor.white.setStroke()
                p.lineWidth = 9
                p.lineJoinStyle = .round
                p.stroke()
            case 3: // Smiley
                UIColor(hex: "#FF6B5B").setFill()
                UIBezierPath(ovalIn: CGRect(x: 22, y: 22, width: 156, height: 156)).fill()
                UIColor.white.setStroke()
                UIBezierPath(ovalIn: CGRect(x: 22, y: 22, width: 156, height: 156)).stroke()
                UIColor.white.setFill()
                UIBezierPath(ovalIn: CGRect(x: 62, y: 68, width: 20, height: 26)).fill()
                UIBezierPath(ovalIn: CGRect(x: 118, y: 68, width: 20, height: 26)).fill()
                let smile = UIBezierPath()
                smile.move(to: CGPoint(x: 62, y: 122))
                smile.addQuadCurve(to: CGPoint(x: 138, y: 122), controlPoint: CGPoint(x: 100, y: 152))
                smile.lineWidth = 10
                smile.lineCapStyle = .round
                smile.stroke()
            case 4: // Retro stripes patch
                let rect = CGRect(x: 20, y: 48, width: 160, height: 104)
                UIBezierPath(roundedRect: rect, cornerRadius: 22).addClip()
                UIColor(hex: "#F1C643").setFill()
                cg.fill(rect)
                UIColor(hex: "#E05A47").setFill()
                cg.fill(CGRect(x: 20, y: 82, width: 160, height: 20))
                UIColor(hex: "#2E5B9E").setFill()
                cg.fill(CGRect(x: 20, y: 112, width: 160, height: 20))
            case 5: // Heart sticker
                let p = UIBezierPath()
                p.move(to: CGPoint(x: 100, y: 168))
                p.addCurve(to: CGPoint(x: 32, y: 78), controlPoint1: CGPoint(x: 64, y: 138), controlPoint2: CGPoint(x: 32, y: 112))
                p.addCurve(to: CGPoint(x: 100, y: 52), controlPoint1: CGPoint(x: 32, y: 34), controlPoint2: CGPoint(x: 82, y: 30))
                p.addCurve(to: CGPoint(x: 168, y: 78), controlPoint1: CGPoint(x: 118, y: 30), controlPoint2: CGPoint(x: 168, y: 34))
                p.addCurve(to: CGPoint(x: 100, y: 168), controlPoint1: CGPoint(x: 168, y: 112), controlPoint2: CGPoint(x: 136, y: 138))
                p.close()
                UIColor(hex: "#E88EB1").setFill()
                p.fill()
                UIColor.white.setStroke()
                p.lineWidth = 9
                p.stroke()
            default:
                break
            }
        }
    }
}

private extension UIColor {
    convenience init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255.0,
                  green: CGFloat((v >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(v & 0xFF) / 255.0,
                  alpha: 1)
    }
}

final class CameraRigRendererDelegate: NSObject, SCNSceneRendererDelegate {
    let rig: CameraRig3D
    init(rig: CameraRig3D) { self.rig = rig }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        rig.tick(time: time)
    }
}

struct CameraModel3DView: UIViewRepresentable {
    var colorway: Colorway
    var dynamicLight: Bool = true

    func makeCoordinator() -> RigBox {
        RigBox()
    }

    func makeUIView(context: Context) -> SCNView {
        let rig = CameraRig3D()
        context.coordinator.attach(rig: rig)
        rig.motionService = MotionService.shared
        rig.applyColorway(colorway)
        let view = SCNView(frame: .zero)
        view.scene = rig.scene
        view.backgroundColor = UIColor.clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        view.delegate = context.coordinator.delegate
        view.pointOfView = rig.scene.rootNode.childNodes.first(where: { $0.camera != nil })

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(RigBox.handlePan(_:)))
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(RigBox.handlePinch(_:)))
        view.addGestureRecognizer(pinch)

        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.rig?.applyColorway(colorway)
        context.coordinator.rig?.motionService = MotionService.shared
    }

    final class RigBox: NSObject {
        var rig: CameraRig3D?
        var delegate: CameraRigRendererDelegate?
        private var lastPoint: CGPoint = .zero

        func attach(rig: CameraRig3D) {
            self.rig = rig
            self.delegate = CameraRigRendererDelegate(rig: rig)
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let rig = rig else { return }
            let p = gr.location(in: gr.view)
            if gr.state == .began {
                lastPoint = p
                rig.isUserDragging = true
            } else if gr.state == .changed {
                let dx = p.x - lastPoint.x
                let dy = p.y - lastPoint.y
                lastPoint = p
                rig.targetYaw += Float(dx) * 0.011
                rig.targetPitch += Float(dy) * 0.009
                rig.targetPitch = max(-0.65, min(1.1, rig.targetPitch))
            } else if gr.state == .ended || gr.state == .cancelled {
                rig.isUserDragging = false
            }
        }

        @objc func handlePinch(_ gr: UIPinchGestureRecognizer) {
            guard let rig = rig else { return }
            rig.targetScale = max(0.65, min(1.65, rig.targetScale * Float(gr.scale)))
            gr.scale = 1.0
        }
    }
}
