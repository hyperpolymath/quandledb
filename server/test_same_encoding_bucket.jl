# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# The `same_encoding` bucket: rows whose stored diagram has the same format
# and the same canonical encoding.
#
# This is the definitional tier, separate from `strong` (same canonical
# quandle presentation) and `weak` (same quandle key). It does not depend on
# which descriptor a row carries, so a record whose presentation could not be
# extracted still finds the rows that store the same diagram.
#
# What the tier can and cannot tell apart depends on the format:
#   * `pd`    — the canonical PD blob carries crossing signs, so a diagram
#               and its mirror image have different encodings.
#   * `gauss` — the Gauss code has no crossing signs. A diagram and its
#               mirror image get the SAME canonical code. The last testset
#               pins that limit so it cannot be forgotten.
#
# Run: julia --project=server server/test_same_encoding_bucket.jl

using Test
using Logging
using Skein
using KnotTheory
using JSON3

include(joinpath(@__DIR__, "quandle_semantic.jl"))
include(joinpath(@__DIR__, "serve.jl"))

function broken_copy(record::KnotRecord, name::String)
    fields = Any[getfield(record, f) for f in fieldnames(KnotRecord)]
    fields[findfirst(==(:name), fieldnames(KnotRecord))] = name
    fields[findfirst(==(:pd_code), fieldnames(KnotRecord))] = "not-a-pd-code"
    KnotRecord(fields...)
end

function with_index(f)
    db = SkeinDB(":memory:")
    path = tempname() * ".db"
    sdb = SemanticIndexDB(path)
    try
        f(db, sdb)
    finally
        close(sdb)
        close(db)
        rm(path; force = true)
    end
end

buckets(sdb, name) = semantic_equivalence_buckets(sdb, name)

@testset "same_encoding bucket" begin
    with_index() do db, sdb
        store!(db, "trefoil_pd", trefoil())
        store!(db, "trefoil_pd_twin", trefoil())
        store!(db, "trefoil_pd_5x", from_braid_word("s1.S1.s1.s1.s1"))
        store!(db, "mirror_pd", from_braid_word("S1.S1.S1"))
        store!(db, "figure_eight_pd", figure_eight())
        store!(db, "gauss_trefoil", Skein.GaussCode([1, -2, 3, -1, 2, -3]))
        store!(db, "gauss_trefoil_twin", Skein.GaussCode([7, -9, 8, -7, 9, -8]))
        store!(db, "gauss_figure_eight", Skein.GaussCode([1, -2, 3, -4, 2, -1, 4, -3]))
        rebuild_semantic_index!(sdb, db)
        with_logger(NullLogger()) do
            upsert_semantic_index!(sdb, broken_copy(fetch_knot(db, "trefoil_pd"), "broken"))
        end

        @testset "PD rows storing one diagram find each other" begin
            @test buckets(sdb, "trefoil_pd").same_encoding == ["broken", "trefoil_pd", "trefoil_pd_twin"]
            @test buckets(sdb, "trefoil_pd_twin").same_encoding == buckets(sdb, "trefoil_pd").same_encoding
        end

        @testset "PD encoding separates mirror images and other diagrams" begin
            se = buckets(sdb, "trefoil_pd").same_encoding
            @test !("mirror_pd" in se)
            @test !("trefoil_pd_5x" in se)
            @test !("figure_eight_pd" in se)
            @test buckets(sdb, "mirror_pd").same_encoding == ["mirror_pd"]
        end

        @testset "a failed extraction still finds its diagram, but not in strong" begin
            b = buckets(sdb, "broken")
            @test b.same_encoding == ["broken", "trefoil_pd", "trefoil_pd_twin"]
            @test isempty(b.strong)
            @test !("broken" in buckets(sdb, "trefoil_pd").strong)
        end

        @testset "Gauss-only rows: same_encoding, never strong" begin
            b = buckets(sdb, "gauss_trefoil")
            @test b.same_encoding == ["gauss_trefoil", "gauss_trefoil_twin"]
            @test isempty(b.strong)
            @test !("gauss_figure_eight" in b.same_encoding)
        end

        @testset "formats never mix" begin
            @test isempty(intersect(buckets(sdb, "gauss_trefoil").same_encoding,
                                    buckets(sdb, "trefoil_pd").same_encoding))
        end

        @testset "combined contains every tier" begin
            for n in ("trefoil_pd", "broken", "gauss_trefoil", "mirror_pd")
                b = buckets(sdb, n)
                @test issubset(b.same_encoding, b.combined)
                @test issubset(b.strong, b.combined)
                @test issubset(b.weak, b.combined)
                @test allunique(b.combined)
            end
        end

        @testset "HTTP payload carries the tier" begin
            resp = handle_semantic_equivalents(db, sdb, "trefoil_pd")
            body = JSON3.read(String(resp.body))
            @test collect(body["same_encoding_candidates"]) == ["broken", "trefoil_pd", "trefoil_pd_twin"]
            @test collect(body["strong_candidates"]) == ["trefoil_pd", "trefoil_pd_twin"]
            @test body["count"] == length(body["combined_candidates"])
        end

        @testset "semantic detail exposes the stored encoding" begin
            d = semantic_to_dict(semantic_row_by_name(sdb, "trefoil_pd"))
            @test d["canonical_diagram"] == fetch_knot(db, "trefoil_pd").canonical_diagram
        end
    end
end

@testset "an index written before the column existed still opens" begin
    path = tempname() * ".db"
    legacy = SQLite.DB(path)
    DBInterface.execute(legacy, """CREATE TABLE quandle_semantic_index (
        knot_name TEXT PRIMARY KEY, descriptor_version TEXT NOT NULL,
        descriptor_hash TEXT NOT NULL, quandle_key TEXT NOT NULL,
        diagram_format TEXT NOT NULL, canonical_representation TEXT NOT NULL,
        component_count INTEGER NOT NULL, crossing_number INTEGER NOT NULL,
        writhe INTEGER NOT NULL, indexed_at TEXT NOT NULL)""")
    DBInterface.execute(legacy, """INSERT INTO quandle_semantic_index VALUES
        ('old_row', 'qpres-v1', 'h', 'k', 'pd', 'c', 1, 3, 3, 'then')""")
    close(legacy)

    sdb = SemanticIndexDB(path)
    b = semantic_equivalence_buckets(sdb, "old_row")
    @test b.strong == ["old_row"]
    # No stored encoding yet: the tier is empty until the row is re-indexed.
    @test isempty(b.same_encoding)
    close(sdb)
    rm(path; force = true)
end

@testset "limit: a Gauss code cannot separate a diagram from its mirror image" begin
    with_index() do db, sdb
        store!(db, "gauss_trefoil", Skein.GaussCode([1, -2, 3, -1, 2, -3]))
        store!(db, "gauss_trefoil_mirror", Skein.GaussCode([-1, 2, -3, 1, -2, 3]))
        rebuild_semantic_index!(sdb, db)
        @test buckets(sdb, "gauss_trefoil").same_encoding == ["gauss_trefoil", "gauss_trefoil_mirror"]
    end
end

println("same-encoding-bucket-tests-ok")
