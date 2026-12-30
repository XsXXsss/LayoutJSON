procedure(wxJsonSelfTest()
  let((doc cells before requested testString decoded contract)
    testString = "{\"text\":\"A\\nB\",\"value\":[null,false,true,{},[],12,-2.5e-4]}"
    decoded = wxOjParse(instring(testString))
    unless(wxOjText(decoded) == "{\"text\":\"A\\nB\",\"value\":[null,false,true,{},[],12,-0.00025]}"
      error("JSON smoke test: JSON types or escapes\n"))
    when(errset(wxOjParse(instring("{\"id\":1,\"id\":2}")) nil)
      error("JSON smoke test: duplicate key accepted\n"))
    unless(wxOjSha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
      error("JSON smoke test: fingerprint mismatch\n"))
    unless(equal(wxOjDbu(list(0.25 -1.0) 2000) list(500 -2000))
      error("JSON smoke test: coordinate scaling\n"))
    doc = wxOjParse(instring("{\"library\":\"Demo\",\"top\":\"Top\",\"cells\":{\"Top\":{\"instances\":{\"A\":{\"master\":\"Leaf\"},\"B\":{\"master\":\"Leaf\"}}},\"Leaf\":{}}}"))
    cells = doc["cells"]
    unless(equal(wxOjOrder(doc) list("Leaf" "Top"))
      error("JSON smoke test: hierarchy order\n"))
    cells["Leaf"] = cells["Top"]
    when(errset(wxOjOrder(doc) nil)
      error("JSON smoke test: cycle accepted\n"))
    before = wxOjParse(instring("{\"shapes\":[{\"type\":\"rect\"}]}"))
    requested = wxOjParse(instring("{\"shapes\":[{\"type\":\"rect\"},{\"type\":\"rect\"}]}"))
    unless(length(wxOjDeltaItems(before requested "shapes")) == 1 &&
           !wxOjDeltaItems(requested requested "shapes")
      error("JSON smoke test: occurrence matching\n"))
    contract = wxOjDeviceSummary(wxOjParse(instring("{\"terminals\":[\"G\"],\"parameters\":{\"fingers\":1}}")))
    when(contract["parameters"] || strlen(contract["nativeSha256"]) != 64
      error("JSON smoke test: compact technology metadata\n"))
    unless(wxOjTechFile("processes" "DemoTech") == "processes/DemoTech.json" &&
        wxOjTechFile("other.json" "DemoTech") == "other.json"
      error("JSON smoke test: process file selection\n"))
    when(errset(wxOjTechFile("processes" "../bad") nil)
      error("JSON smoke test: unsafe technology name accepted\n"))
    unless(equal(wxOjCatalogLibraries("DemoTech" '("DemoTech" "DemoTech")) '("DemoTech"))
      error("JSON smoke test: duplicate library handling\n"))
    when(errset(wxOjNextLayoutFile('("Demo" "../escape" "layout") ".") nil)
      error("JSON smoke test: unsafe output name accepted\n"))
    printf("LayoutJSON: smoke tests passed; no design database modified.\n")
    t))
