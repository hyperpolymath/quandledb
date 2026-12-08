# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# A fallback descriptor must never stand in the strong bucket, and a failed
# extraction must be reported.
#
# `semantic_descriptor` falls back to a structural descriptor
# (`fallback-v1`: a hash of the canonical Gauss code) in two cases: the record
# has no PD code, or it has one and presentation extraction throws. The
# strong bucket claims "same canonical quandle presentation". A fallback
# descriptor carries no presentation, so it cannot support that claim.
#
# Run: julia --project=server server/test_fallback_bucket.jl

using Test
using Logging
using Skein
using KnotTheory

include(joinpath(@__DIR__, "quandle_semantic.jl"))
include(joinpath(@__DIR__, "serve.jl"))

# Copy of `record` under a new name with an undecodable PD code, so that
# presentation extraction is forced to fail.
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

version_of(sdb, name) = semantic_to_dict(semantic_row_by_name(sdb, name))["descriptor_version"]

@testset "forced extraction failure" begin
    with_index() do db, sdb
        store!(db, "trefoil_pd", trefoil())
        store!(db, "trefoil_pd_twin", trefoil())
        store!(db, "gauss_only", Skein.GaussCode([1, -2, 3, -1, 2, -3]))
        store!(db, "gauss_only_twin", Skein.GaussCode([1, -2, 3, -1, 2, -3]))
        good = fetch_knot(db, "trefoil_pd")
        broken_a = broken_copy(good, "broken_a")
        broken_b = broken_copy(good, "broken_b")

        @testset "the corrupted PD code really does fail to decode" begin
            @test_throws Exception Skein.to_planardiagram(broken_a)
        end

        @testset "the failure is reported, not swallowed" begin
            @test_logs (:warn, r"broken_a") match_mode = :any upsert_semantic_index!(sdb, broken_a)
        end

        with_logger(NullLogger()) do
            upsert_semantic_index!(sdb, broken_b)
        end
        for name in ("trefoil_pd", "trefoil_pd_twin", "gauss_only", "gauss_only_twin")
            upsert_semantic_index!(sdb, fetch_knot(db, name))
        end

        real = ["trefoil_pd", "trefoil_pd_twin"]
        fallback = ["broken_a", "broken_b", "gauss_only", "gauss_only_twin"]

        @testset "descriptor versions are as expected" begin
            @test all(version_of(sdb, n) == "qpres-v1" for n in real)
            @test all(version_of(sdb, n) == "fallback-v1" for n in fallback)
        end

        @testset "a real descriptor still finds its real twin" begin
            @test semantic_equivalence_buckets(sdb, "trefoil_pd").strong == real
        end

        @testset "no fallback row beside a real one in a strong bucket" begin
            for r in real, f in fallback
                @test !(f in semantic_equivalence_buckets(sdb, r).strong)
                @test !(r in semantic_equivalence_buckets(sdb, f).strong)
            end
        end

        @testset "no fallback row in any strong bucket: $f" for f in fallback
            for n in vcat(real, fallback)
                @test !(f in semantic_equivalence_buckets(sdb, n).strong)
            end
            @test isempty(semantic_equivalence_buckets(sdb, f).strong)
        end

        @testset "fallback matches stay visible as weak candidates" begin
            @test "broken_b" in semantic_equivalence_buckets(sdb, "broken_a").weak
            @test "broken_b" in semantic_equivalence_buckets(sdb, "broken_a").combined
        end
    end
end

@testset "a record with no PD code falls back without a failure report" begin
    with_index() do db, sdb
        store!(db, "gauss_only", Skein.GaussCode([1, -2, 3, -1, 2, -3]))
        @test_logs min_level = Logging.Warn upsert_semantic_index!(sdb, fetch_knot(db, "gauss_only"))
    end
end

println("fallback-bucket-tests-ok")
