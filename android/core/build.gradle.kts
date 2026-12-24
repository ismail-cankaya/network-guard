// Android motorunun Android'e bağlı olmayan bölümü: kurallar, sözleşme, DNS iletisi ve paketler.
// Go motoruyla aynı örneklerle (contract/vectors) sınanır.
plugins {
    id("org.jetbrains.kotlin.jvm")
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

// Ortak listeler programın içine girer.
sourceSets.main {
    resources.srcDir("../../contract/data")
}

dependencies {
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
    testImplementation(platform("org.junit:junit-bom:5.11.4"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.test {
    useJUnitPlatform()
    inputs.dir("../../contract")
    systemProperty("netguard.vectors", rootDir.resolve("../contract/vectors").canonicalPath)
}
