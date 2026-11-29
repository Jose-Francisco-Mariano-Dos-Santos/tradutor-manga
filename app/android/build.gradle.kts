allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// plugins antigos (ex.: opencv_core) compilam contra um Android velho; as
// bibliotecas androidx atuais exigem 34+. Força o mesmo compileSdk do app.
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            extensions.getByName("android").withGroovyBuilder { "compileSdkVersion"(36) }
        }
        if (name == "opencv_core") {
            // OpenCV só com core/imgproc/imgcodecs/photo: biblioteca nativa bem menor
            val script = rootProject.file("opencv_modulos.sh").absolutePath
            extensions.getByName("android").withGroovyBuilder {
                "getDefaultConfig"()!!.withGroovyBuilder {
                    "getExternalNativeBuild"()!!.withGroovyBuilder {
                        "getCmake"()!!.withGroovyBuilder { "arguments"("-DDART_EXECUTABLE=$script") }
                    }
                }
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
