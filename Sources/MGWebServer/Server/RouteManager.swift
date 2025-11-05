//
//  RouteManager.swift
//  WebServer
//
//  Created by Mortgy on 6/2/24.
//

import Foundation

public class RouteManager {
    // Updated to support both synchronous and asynchronous routes
    private var routes: [String: (HTTPRequest, @escaping (HTTPResponse) -> Void) -> Void] = [:]

    // Serial queue for thread-safe access to routes dictionary
    private let routeQueue = DispatchQueue(label: "com.mgwebserver.routemanager", attributes: [])

    public init() {}

    // Add a synchronous route
    public func addRoute(path: String, handler: @escaping (HTTPRequest) -> HTTPResponse) {
        routeQueue.async { [weak self] in
            self?.routes[path] = { request, completion in
                let response = handler(request)
                completion(response) // Convert sync handler to async-compatible
            }
        }
    }

    // Add an asynchronous route
    public func addAsyncRoute(path: String, handler: @escaping (HTTPRequest, @escaping (HTTPResponse) -> Void) -> Void) {
        routeQueue.async { [weak self] in
            self?.routes[path] = handler
        }
    }

    // Handle an incoming request
    public func handleRequest(_ request: HTTPRequest, completion: @escaping (HTTPResponse) -> Void) {
        routeQueue.async { [weak self] in
            guard let self = self else { return }

            if let handler = self.routes[request.path] {
                handler(request, completion)
            } else {
                let notFoundResponse = HTTPResponse(
                    statusCode: 404,
                    headers: ["Content-Type": "text/plain"],
                    body: "Not Found".data(using: .utf8)
                )
                completion(notFoundResponse)
            }
        }
    }

    // Add static routes
    public func addStaticRoute(forBasePath basePath: String, directoryPath: String) {
        addRoute(path: basePath) { request in
            // Validate and sanitize the requested path to prevent directory traversal
            guard let validatedPath = self.validateAndSanitizePath(requestPath: request.path, baseDirectory: directoryPath) else {
                return HTTPResponse(
                    statusCode: 403,
                    headers: ["Content-Type": "text/plain"],
                    body: "Forbidden: Invalid path".data(using: .utf8)
                )
            }

            if let fileData = try? Data(contentsOf: URL(fileURLWithPath: validatedPath)) {
                let mimeType = self.mimeType(for: validatedPath)
                return HTTPResponse(statusCode: 200, headers: ["Content-Type": mimeType], body: fileData)
            } else {
                return HTTPResponse(
                    statusCode: 404,
                    headers: ["Content-Type": "text/plain"],
                    body: "File Not Found".data(using: .utf8)
                )
            }
        }
    }

    // Validates path and prevents directory traversal attacks
    private func validateAndSanitizePath(requestPath: String, baseDirectory: String) -> String? {
        // Get the absolute path for the base directory
        let baseURL = URL(fileURLWithPath: baseDirectory).standardized

        // Construct the requested file path
        let requestedURL = baseURL.appendingPathComponent(requestPath).standardized

        // Get the resolved canonical paths
        let basePath = baseURL.path
        let resolvedPath = requestedURL.path

        // Ensure the resolved path starts with the base directory path
        // This prevents directory traversal attacks using "../"
        guard resolvedPath.hasPrefix(basePath) else {
            print("Security: Directory traversal attempt detected - \(requestPath)")
            return nil
        }

        return resolvedPath
    }

    // Determine MIME type
    private func mimeType(for path: String) -> String {
        if path.hasSuffix(".html") {
            return "text/html"
        } else if path.hasSuffix(".css") {
            return "text/css"
        } else if path.hasSuffix(".js") {
            return "application/javascript"
        } else if path.hasSuffix(".png") {
            return "image/png"
        } else if path.hasSuffix(".jpg") {
            return "image/jpeg"
        } else if path.hasSuffix(".gif") {
            return "image/gif"
        } else {
            return "application/octet-stream"
        }
    }
}
