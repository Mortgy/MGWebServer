//
//  RequestHandler.swift
//  WebServer
//
//  Created by Muhammed Mortgy on 05.06.24.
//

import Foundation
import Network

class RequestHandler {
    private let routeManager: RouteManager
    private weak var server: MGWebServer?

    // Maximum request size: 10 MB to prevent memory exhaustion
    private let maxRequestSize: Int = 10 * 1024 * 1024

    // Track accumulated data per connection to enforce size limits
    private var connectionDataMap: [ObjectIdentifier: Data] = [:]
    private let mapQueue = DispatchQueue(label: "com.mgwebserver.requesthandler.map")

    init(routeManager: RouteManager, server: MGWebServer) {
        self.routeManager = routeManager
        self.server = server
    }

    func handleConnection(_ connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self] newState in
            switch newState {
            case .ready:
                print("Client connected: \(connection.endpoint)")
                self?.receive(on: connection)
            case let .failed(error):
                print("Client connection failed: \(error)")
                self?.cleanupConnection(connection)
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: .main)
    }

    private func receive(on connection: NWConnection, accumulatedData: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }

            var newAccumulatedData = accumulatedData

            if let data = data, !data.isEmpty {
                newAccumulatedData.append(data)

                // Check if request size exceeds maximum
                if newAccumulatedData.count > self.maxRequestSize {
                    print("Request too large: \(newAccumulatedData.count) bytes")
                    let response = HTTPResponse(
                        statusCode: 413,
                        headers: ["Content-Type": "text/plain"],
                        body: "Request Entity Too Large".data(using: .utf8)
                    )
                    connection.send(content: response.buildResponse(), completion: .contentProcessed({ _ in
                        self.cleanupConnection(connection)
                        connection.cancel()
                    }))
                    return
                }
            }

            if isComplete || error != nil {
                if !newAccumulatedData.isEmpty {
                    self.handleRequest(data: newAccumulatedData, on: connection)
                } else {
                    self.cleanupConnection(connection)
                    connection.cancel()
                }
            } else {
                // Dispatch next receive to avoid stack overflow from deep recursion
                DispatchQueue.main.async {
                    self.receive(on: connection, accumulatedData: newAccumulatedData)
                }
            }
        }
    }

    private func cleanupConnection(_ connection: NWConnection) {
        let connectionID = ObjectIdentifier(connection)
        mapQueue.async { [weak self] in
            self?.connectionDataMap.removeValue(forKey: connectionID)
        }
    }

    private func handleRequest(data: Data, on connection: NWConnection) {
        guard let request = HTTPRequest(data: data) else {
            let response = HTTPResponse(
                statusCode: 400,
                headers: ["Content-Type": "text/plain"],
                body: "Bad Request".data(using: .utf8)
            )
            connection.send(content: response.buildResponse(), completion: .contentProcessed({ [weak self] _ in
                self?.cleanupConnection(connection)
                connection.cancel()
            }))
            return
        }

        // Use the asynchronous `handleRequest` function from RouteManager
        routeManager.handleRequest(request) { [weak self] response in
            connection.send(content: response.buildResponse(), completion: .contentProcessed({ _ in
                self?.cleanupConnection(connection)
                connection.cancel()
            }))
        }
    }
}
