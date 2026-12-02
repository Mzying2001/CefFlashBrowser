#include "utilscli.h"
#include <msclr/marshal_cppstd.h>

using namespace System;
using namespace System::Text;

System::String^ utils::ToSystemString(const std::string& str)
{
    if (str.empty()) {
        return String::Empty;
    }
    return gcnew String(str.c_str(), 0, (int)str.size(), Encoding::UTF8);
}

std::string utils::ToStdString(System::String^ str)
{
    if (String::IsNullOrEmpty(str)) {
        return std::string();
    }
    array<Byte>^ bytes = Encoding::UTF8->GetBytes(str);
    pin_ptr<Byte> pinned = &bytes[0];
    return std::string(reinterpret_cast<const char*>(pinned), bytes->Length);
}

std::wstring utils::ToStdWideString(System::String^ str)
{
    return String::IsNullOrEmpty(str) ? std::wstring() : msclr::interop::marshal_as<std::wstring>(str);
}

array<System::Byte>^ utils::ToByteArray(const std::vector<uint8_t>& vec)
{
    int i = 0;
    auto arr = gcnew array<Byte>((int)vec.size());

    for (uint8_t b : vec) {
        arr[i++] = b;
    }
    return arr;
}

std::vector<uint8_t> utils::ToByteVector(array<System::Byte>^ arr)
{
    std::vector<uint8_t> vec;
    vec.reserve(arr->Length);

    for each (Byte b in arr) {
        vec.push_back(b);
    }
    return vec;
}

System::DateTime utils::ToSystemDateTime(double timestamp)
{
    DateTime utc = DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind::Utc).AddMilliseconds(timestamp);
    return utc.ToLocalTime();
}

double utils::ToTimestamp(System::DateTime datetime)
{
    DateTime utc = datetime.ToUniversalTime();
    return (utc - DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind::Utc)).TotalMilliseconds;
}
