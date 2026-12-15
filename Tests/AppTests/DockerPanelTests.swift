import XCTest
import LanguageKit
@testable import UEditorKit

final class DockerPanelTests: XCTestCase {
    private let containers = [
        DockerContainer(id: "1", name: "b-db", image: "postgres:16", state: "exited", status: "Exited (0) 1 day ago"),
        DockerContainer(id: "2", name: "z-web", image: "nginx", state: "running", status: "Up 1 hour",
                        ports: "0.0.0.0:8080->80/tcp"),
        DockerContainer(id: "3", name: "a-api", image: "node:22", state: "running", status: "Up 2 hours",
                        labels: ["com.docker.compose.project": "shop"]),
    ]

    func testRunningContainersComeFirstThenByName() {
        let sorted = DockerListFilter.containers(containers, query: "")
        XCTAssertEqual(sorted.map(\.name), ["a-api", "z-web", "b-db"])
    }

    func testContainerFilterMatchesNameImageStatusPortsAndProject() {
        XCTAssertEqual(DockerListFilter.containers(containers, query: "web").map(\.name), ["z-web"])
        XCTAssertEqual(DockerListFilter.containers(containers, query: "POSTGRES").map(\.name), ["b-db"])
        XCTAssertEqual(DockerListFilter.containers(containers, query: "exited").map(\.name), ["b-db"])
        XCTAssertEqual(DockerListFilter.containers(containers, query: "8080").map(\.name), ["z-web"])
        XCTAssertEqual(DockerListFilter.containers(containers, query: " shop ").map(\.name), ["a-api"])
        XCTAssertEqual(DockerListFilter.containers(containers, query: "nothing"), [])
    }

    func testOtherListsFilter() {
        let images = [DockerImage(id: "sha256:1", repository: "nginx", tag: "latest"),
                      DockerImage(id: "sha256:2", repository: "redis", tag: "7")]
        XCTAssertEqual(DockerListFilter.images(images, query: "redis").map(\.repository), ["redis"])
        XCTAssertEqual(DockerListFilter.images(images, query: "").count, 2)
        let volumes = [DockerVolume(name: "shop_data"), DockerVolume(name: "cache")]
        XCTAssertEqual(DockerListFilter.volumes(volumes, query: "data").map(\.name), ["shop_data"])
        let networks = [DockerNetwork(id: "1", name: "bridge", driver: "bridge", scope: "local"),
                        DockerNetwork(id: "2", name: "shop_default", driver: "bridge", scope: "local")]
        XCTAssertEqual(DockerListFilter.networks(networks, query: "shop").map(\.name), ["shop_default"])
    }

    func testComposeEntriesListProjectsThenUnusedFiles() {
        let projects = [DockerComposeProject(name: "shop", status: "running(2)", configFiles: ["/w/shop/compose.yaml"])]
        let service = DockerComposeService(id: "c1", name: "shop-web-1", service: "web", state: "running")
        let entries = DockerComposeEntry.entries(
            projects: projects, services: ["shop": [service]],
            workspaceFiles: ["/w/shop/compose.yaml", "/w/app/docker-compose.yml"])
        XCTAssertEqual(entries.map(\.id), ["project:shop", "file:/w/app/docker-compose.yml"])
        XCTAssertEqual(entries[0].services, [service])
        XCTAssertTrue(entries[0].isRunning)
        XCTAssertEqual(entries[0].projectName, "shop")
        XCTAssertEqual(entries[1].name, "docker-compose.yml")
        XCTAssertNil(entries[1].projectName)
        XCTAssertEqual(entries[1].status, "Not Created")
        XCTAssertFalse(entries[1].isRunning)
        XCTAssertEqual(entries[1].files, ["/w/app/docker-compose.yml"])
    }

    #if os(macOS)
    func testDevContainerSummary() {
        let path = "/w/.devcontainer/devcontainer.json"
        XCTAssertEqual(DevContainerConfig(path: path, name: "A", source: .image("node:22")).sourceSummary, "Image node:22")
        XCTAssertEqual(DevContainerConfig(path: path, name: "A", source: .dockerfile(dockerfile: "/w/.devcontainer/Dockerfile",
                                                                                     context: "/w", args: [:])).sourceSummary,
                       "Dockerfile Dockerfile")
        XCTAssertEqual(DevContainerConfig(path: path, name: "A", source: .compose(files: ["/w/c.yaml"], service: "app")).sourceSummary,
                       "Compose service app")
    }
    #endif
}
