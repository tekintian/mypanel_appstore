-- test_smart_hybrid_cache.lua
-- Integration tests for Smart Hybrid Cache Backend
-- Run with: resty test_smart_hybrid_cache.lua

local cache_adapter = require("waf.lib.cache_adapter")
local cjson = require("cjson")

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
    if actual == expected then
        print("✅ PASS: " .. msg)
        passed = passed + 1
    else
        print("❌ FAIL: " .. msg)
        print("   Expected: " .. tostring(expected))
        print("   Actual:   " .. tostring(actual))
        failed = failed + 1
    end
end

local function assert_not_nil(value, msg)
    if value ~= nil then
        print("✅ PASS: " .. msg)
        passed = passed + 1
    else
        print("❌ FAIL: " .. msg .. " (got nil)")
        failed = failed + 1
    end
end

print("\n========================================")
print("WAF Smart Hybrid Cache - Integration Tests")
print("========================================\n")

-- Test 1: Create smart hybrid cache with File L2
print("Test 1: Create smart hybrid cache (L2=File)")
local config_file = {
    cache_type = "smart",
    smart_l2_backend = "file",
    file_cache_dir = "/tmp/waf_test_cache",
    cache_ttl = 3600,
    enable_monitoring = true
}

local cache = cache_adapter.create_cache(config_file)
assert_not_nil(cache, "Smart hybrid cache created")
assert_eq(cache.l1 ~= nil, true, "L1 (shared_dict) initialized")
assert_eq(cache.l2 ~= nil, true, "L2 (File backend) initialized")

-- Test 2: Set and Get (L1 Hit)
print("\nTest 2: Set and Get (L1 Hit)")
cache:set("test_key_1", "test_value_1", 3600)
local value = cache:get("test_key_1")
assert_eq(value, "test_value_1", "Value retrieved from L1")

-- Test 3: Set and Get (L2 Miss then Backfill)
print("\nTest 3: Set and Get (L2 persistence)")
cache:set("test_key_2", "test_value_2", 3600)
local value2 = cache:get("test_key_2")
assert_eq(value2, "test_value_2", "Value persisted and retrieved")

-- Test 4: Delete from both L1 and L2
print("\nTest 4: Delete from both layers")
cache:set("test_key_3", "test_value_3", 3600)
cache:delete("test_key_3")
local value3 = cache:get("test_key_3")
assert_eq(value3, nil, "Value deleted from both layers")

-- Test 5: Statistics tracking
print("\nTest 5: Statistics tracking")
local stats = cache:get_stats()
assert_not_nil(stats, "Stats returned")
print("   L1 Hits: " .. (stats.l1_hits or 0))
print("   L2 Hits: " .. (stats.l2_hits or 0))
print("   Misses:  " .. (stats.misses or 0))
print("   Errors:  " .. (stats.errors or 0))
print("   Hit Rate: " .. (stats.hit_rate or "0%"))

-- Test 6: Create smart hybrid cache with Redis L2
print("\nTest 6: Create smart hybrid cache (L2=Redis)")
local config_redis = {
    cache_type = "smart",
    smart_l2_backend = "redis",
    redis_host = "127.0.0.1",
    redis_port = 6379,
    redis_db = 0,
    redis_password = "",
    redis_timeout = 1000,
    redis_pool_size = 100,
    cache_ttl = 3600
}

-- Note: This test requires Redis running
local cache_redis = cache_adapter.create_cache(config_redis)
if cache_redis then
    assert_not_nil(cache_redis, "Smart hybrid cache with Redis L2 created")

    -- Test Redis L2
    cache_redis:set("redis_test_key", "redis_test_value", 3600)
    local redis_value = cache_redis:get("redis_test_key")
    assert_eq(redis_value, "redis_test_value", "Value stored in Redis L2")
else
    print("⚠️  SKIP: Redis not available")
end

-- Test 7: Pure mode comparison (shared_dict)
print("\nTest 7: Pure shared_dict mode")
local config_pure = {
    cache_type = "shared_dict",
    cache_ttl = 3600
}
local cache_pure = cache_adapter.create_cache(config_pure)
assert_not_nil(cache_pure, "Pure shared_dict cache created")
cache_pure:set("pure_key", "pure_value", 3600)
local pure_value = cache_pure:get("pure_key")
assert_eq(pure_value, "pure_value", "Pure mode works correctly")

-- Test 8: Pure mode comparison (File)
print("\nTest 8: Pure File mode")
local config_file_pure = {
    cache_type = "file",
    file_cache_dir = "/tmp/waf_test_cache_pure",
    cache_ttl = 3600
}
local cache_file = cache_adapter.create_cache(config_file_pure)
assert_not_nil(cache_file, "Pure File cache created")
cache_file:set("file_key", "file_value", 3600)
local file_value = cache_file:get("file_key")
assert_eq(file_value, "file_value", "Pure File mode works correctly")

-- Summary
print("\n========================================")
print("Test Summary")
print("========================================")
print("Passed: " .. passed)
print("Failed: " .. failed)
print("Total:  " .. (passed + failed))

if failed == 0 then
    print("\n🎉 All tests passed!")
    os.exit(0)
else
    print("\n❌ Some tests failed!")
    os.exit(1)
end
