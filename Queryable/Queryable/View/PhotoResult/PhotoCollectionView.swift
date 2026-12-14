//
//  PhotosCollectionView.swift
//  Queryable
//
//  Created by Ke Fang on 2022/12/26.
//

/*
See the License.txt file for this sample’s licensing information.
*/

import SwiftUI
import os.log

struct PhotoCollectionView: View {
    //all photos grid
    @ObservedObject var photoSearcher: PhotoSearcher
    
    @Environment(\.displayScale) private var displayScale
        
    private static let itemSpacing = 2.0
    private static let itemCornerRadius = 15.0
    private static let itemSize = CGSize(width: 108, height: 108)
    
    private var imageSize: CGSize {
        return CGSize(width: Self.itemSize.width * min(displayScale, 3), height: Self.itemSize.height * min(displayScale, 3))
    }
    
    // Somewhere in my view struct
    private let threeColumnGrid = [
        GridItem(.flexible(minimum: 40), spacing: itemSpacing),
        GridItem(.flexible(minimum: 40), spacing: itemSpacing),
        GridItem(.flexible(minimum: 40), spacing: itemSpacing),
    ]
    
    private let columns = [
        GridItem(.adaptive(minimum: itemSize.width, maximum: itemSize.height), spacing: itemSpacing)
    ]
    
    var body: some View {
        ScrollView {
            LazyVGrid(columns: threeColumnGrid, alignment: .center, spacing: PhotoCollectionView.itemSpacing) {
                ForEach(photoSearcher.searchResultPhotoAssets) { asset in
                    GeometryReader { gr in
                        if photoSearcher.isSelecting {
                            Button {
                                photoSearcher.toggleSelection(asset)
                            } label: {
                                photoItemView(asset: asset)
                                    .scaledToFit()
                                    .frame(height: gr.size.height)
                                    .overlay(alignment: .topTrailing) {
                                        let picked = photoSearcher.selectedIDs.contains(asset.id)
                                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(picked ? Color.blue : Color.white)
                                            .background(Circle().fill(picked ? Color.white : Color.clear))
                                            .shadow(radius: 2)
                                            .padding(5)
                                    }
                                    .opacity(photoSearcher.selectedIDs.contains(asset.id) ? 0.75 : 1)
                            }
                            .buttonStyle(.plain)
                        } else {
                            NavigationLink {
                                PhotoView(asset: asset, cache: photoSearcher.photoCollection.cache, photoSearcher: photoSearcher)
                            } label: {
                                photoItemView(asset: asset)
                                    .scaledToFit()
                                    .frame(height: gr.size.height)
                            }
                        }
                    }
                    .clipped()
                    .aspectRatio(1, contentMode: .fill)
                }
            }
//            .padding([.vertical], Self.itemSpacing)
            
//            LazyVGrid(columns: columns, spacing: Self.itemSpacing) {
//                ForEach(photoSearcher.searchResultPhotoAssets) { asset in
//                    NavigationLink {
//                        PhotoView(asset: asset, cache: photoSearcher.photoCollection.cache, photoSearcher: photoSearcher)
//                    } label: {
//                        photoItemView(asset: asset)
//                    }
//                    .buttonStyle(.borderless)
//                    .accessibilityLabel(asset.accessibilityLabel)
//                }
//            }
//            .padding([.vertical], Self.itemSpacing)
        }
//        .navigationTitle(photoSearcher.photoCollection.albumName ?? "Gallery")
//        .navigationBarTitleDisplayMode(.inline)
//        .statusBar(hidden: false)
    }
    
    private func photoItemView(asset: PhotoAsset) -> some View {
        PhotoItemView(asset: asset, cache: photoSearcher.photoCollection.cache, imageSize: imageSize)
//            .frame(width: Self.itemSize.width, height: Self.itemSize.height)
//            .clipped()
//            .cornerRadius(Self.itemCornerRadius)
            .overlay(alignment: .bottomLeading) {
                if asset.isFavorite {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.3), radius: 5, x: 0, y: 1)
                        .font(.callout)
                        .offset(x: 4, y: -4)
                }
            }
            .onAppear {
                Task {
                    await photoSearcher.photoCollection.cache.startCaching(for: [asset], targetSize: imageSize)
                }
            }
            .onDisappear {
                Task {
                    await photoSearcher.photoCollection.cache.stopCaching(for: [asset], targetSize: imageSize)
                }
            }
    }
}


// MARK: - Selection bar and Move menu (Humaneers fork)

import Photos

/// Select / Done above the results, with Move for the selected photos.
struct SelectionBar: View {
    @ObservedObject var photoSearcher: PhotoSearcher

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if photoSearcher.isSelecting {
                    Text("\(photoSearcher.selectedIDs.count) selected")
                        .font(.subheadline)
                        .monospacedDigit()
                    Spacer()
                    Button("All") { photoSearcher.selectAllResults() }
                    MoveMenu(assets: { photoSearcher.selectedPHAssets }) { hidden, message in
                        photoSearcher.didMove(photoSearcher.selectedIDs, hidden: hidden, message: message)
                    } content: {
                        Label("Move", systemImage: "folder")
                    }
                    .disabled(photoSearcher.selectedIDs.isEmpty)
                    Button("Done") { photoSearcher.endSelection() }
                        .fontWeight(.semibold)
                } else {
                    Spacer()
                    Button("Select") {
                        photoSearcher.moveMessage = nil
                        photoSearcher.isSelecting = true
                    }
                }
            }
            if let message = photoSearcher.moveMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}

/// Destinations for a move: the Hidden album, an existing album, or a new one.
struct MoveMenu<Content: View>: View {
    let assets: () -> [PHAsset]
    /// hidden: whether the photos left the Library. message: what happened, for the UI.
    let onDone: (_ hidden: Bool, _ message: String) -> Void
    @ViewBuilder let content: () -> Content

    @State private var albums: [PHAssetCollection] = []
    @State private var askNewAlbum = false
    @State private var newAlbumName = ""

    var body: some View {
        Menu {
            Button {
                run(hidden: true, done: "Hid") { try await PhotoMover.hide($0) }
            } label: {
                Label("Hidden album (leaves Library)", systemImage: "eye.slash")
            }
            Section("Add to album (also stays in Library)") {
                Button {
                    newAlbumName = ""
                    askNewAlbum = true
                } label: {
                    Label("New Album…", systemImage: "plus.rectangle.on.folder")
                }
                ForEach(albums, id: \.localIdentifier) { album in
                    Button(album.localizedTitle ?? "Untitled") {
                        let title = album.localizedTitle ?? "album"
                        run(hidden: false, done: "Added", to: title) { try await PhotoMover.add($0, to: album) }
                    }
                }
            }
        } label: {
            content()
        }
        .onAppear { albums = PhotoMover.userAlbums() }
        .alert("New Album", isPresented: $askNewAlbum) {
            TextField("Album name", text: $newAlbumName)
            Button("Move") {
                let title = newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                run(hidden: false, done: "Added", to: title) { try await PhotoMover.add($0, toNewAlbum: title) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func run(hidden: Bool, done verb: String, to album: String? = nil,
                     _ action: @escaping ([PHAsset]) async throws -> Void) {
        let picked = assets()
        guard !picked.isEmpty else { return }
        Task { @MainActor in
            do {
                try await action(picked)
                let noun = picked.count == 1 ? "1 photo" : "\(picked.count) photos"
                let message = album.map { "\(verb) \(noun) to “\($0)”." }
                    ?? "\(verb) \(noun). Find them in Photos › Albums › Hidden."
                albums = PhotoMover.userAlbums()
                onDone(hidden, message)
            } catch {
                onDone(false, "Nothing was moved. \(error.localizedDescription)")
            }
        }
    }
}
