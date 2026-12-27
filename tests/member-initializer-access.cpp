// A trait probes the public constructor from outside. The initializer itself
// still has the access of the class that declared the member.
#include <type_traits>
#include <vector>

class Outer {
    static constexpr unsigned none = ~0u;
    Outer() = default;
public:
    struct Table {
        struct Bucket {
            unsigned slot = none;
            unsigned qualified = Outer::none;
        };
    };
    struct Check {
        bool can_construct_outer = std::is_default_constructible_v<Outer>;
        unsigned slot = none;
    };
};

using Bucket = Outer::Table::Bucket;
static_assert(std::is_default_constructible_v<Bucket>);
static_assert(std::is_nothrow_constructible_v<Bucket>);
static_assert(std::is_default_constructible_v<Outer::Check>);
static_assert(!std::is_default_constructible_v<Outer>);

template<class T> concept ExposesNone = requires { T::none; };
static_assert(!ExposesNone<Outer>);

class Source {
    static constexpr int value = 23;
    friend struct Reader;
};
struct Reader { int value = Source::value; };
static_assert(std::is_default_constructible_v<Reader>);

int main() {
    std::vector<Bucket> buckets;
    buckets.resize(2);
    Outer::Check check;
    return buckets[0].slot != ~0u || buckets[1].qualified != ~0u
        || check.can_construct_outer || check.slot != ~0u || Reader{}.value != 23;
}
