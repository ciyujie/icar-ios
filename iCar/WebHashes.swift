import Foundation

/// 构建时由 scripts/gen-web-hashes.py 生成。启动时拿它和包里的网页文件比对。
enum WebHashes {
    static let map: [String: String] = [
        "index.html": "c8e1f691feb68c7d710ea9ba8c9602f364bd801308a42919dd0b5bd74dab585d",
        "js/app.js": "0ad3b462079e752d68a3cc24d1e04267eb96138008a0c361575f049c6a33cfa2",
        "js/viewer3d.js": "b127e46a873cfaa305fb0241a2b90bb8e6bd1ec51a97edf8a755e15c4fbd95f1",
        "js/overlay.js": "19c3bf575bae8adbcb9862c63e24eec089163f6a85178880a739d4d3bded951f",
        "css/app.css": "30ad7e7882e25fb7af1c7f37e52a982fa11049b703a20e23868e6fc8eed60d42",
    ]
}
