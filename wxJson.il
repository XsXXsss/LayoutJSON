procedure(wxOjWrite(port value)
  let((sep item)
    cond(
      (null(value) fprintf(port "null"))
      (value == t fprintf(port "true"))
      (stringp(value) fprintf(port "%L" value))
      (integerp(value) fprintf(port "%d" value))
      (floatp(value) fprintf(port "%.17g" value))
      (listp(value)
        fprintf(port "[")
        sep = ""
        foreach(item value
          fprintf(port "%s" sep)
          wxOjWrite(port item)
          sep = ",")
        fprintf(port "]"))
      (t error("JSON: unsupported value %L\n" value)))))

procedure(wxOjRow(port row)
  if(tablep(port)
    then wxOjCollect(port row)
    else
      wxOjWrite(port row)
      fprintf(port "\n")))

procedure(wxOjKey(obj)
  list(obj~>libName obj~>cellName obj~>viewName))

procedure(wxOjNet(obj)
  when(obj~>net obj~>net~>name))

procedure(wxOjCheckProps(obj allowed)
  let((extra)
    extra = setof(prop obj~>prop !member(prop~>name allowed))
    when(extra
      error("JSON: unsupported %L properties %L in %L\n"
        obj~>objType extra~>name wxOjKey(obj~>cellView)))))

procedure(wxOjParams(master)
  foreach(mapcar param master~>parameters~>value
    list(param~>name param~>valueType param~>value)))

procedure(wxOjTechHeader(port technology)
  let((units)
    unless(technology error("JSON: no attached technology\n"))
    units = techGetDBUPerUU(technology "maskLayout")
    wxOjRow(port list("tech" technology~>libName units techGetMfgGridResolution(technology)))))

procedure(wxOjLpp(port technology lpp)
  let((layer purpose)
    layer = techGetLayerNum(technology car(lpp))
    purpose = techGetPurposeNum(technology cadr(lpp))
    unless(layer && purpose error("JSON: unknown layer/purpose %L\n" lpp))
    wxOjRow(port list("layer" lpp layer purpose))))

procedure(wxOjViaDef(port technology viaName)
  let((defn)
    defn = techFindViaDefByName(technology viaName)
    unless(defn && member(defn~>objType '("stdViaDef" "customViaDef"))
      error("JSON: missing or unsupported viaDef %L\n" viaName))
    wxOjRow(port list("viaDef" viaName defn~>layer1~>name defn~>layer1Num
      defn~>layer2~>name defn~>layer2Num defn~>params
      defn~>implant1~>name defn~>implant2~>name defn~>wellOrSubstrate~>name
      defn~>objType when(defn~>objType == "customViaDef" wxOjKey(defn))))))

procedure(wxOjHasData(key)
  let((file)
    file = ddGetObj(car(key) cadr(key) caddr(key) "*")
    file && file~>readPath && isFile(file~>readPath) && fileLength(file~>readPath) > 0))

procedure(wxOjReadMaster(key)
  let((cv)
    unless(wxOjHasData(key)
      error("JSON: missing or empty master %L\n" key))
    cv = dbOpenCellViewByType(car(key) cadr(key) caddr(key) "" "r")
    unless(cv error("JSON: cannot read %L\n" key))
    cv))

procedure(wxOjDevice(port key)
  let((master cdf)
    master = wxOjReadMaster(key)
    unwindProtect(
      progn(
        when(dbIsCellViewModified(master) error("JSON: unsaved PDK master %L\n" key))
        cdf = cdfGetCellCDF(ddGetObj(car(key) cadr(key)))
        wxOjRow(port list("device" key cdf~>pdkVersion~>defValue
          wxOjParams(master) master~>terminals~>name master~>bBox)))
      dbClose(master))))

procedure(wxOjDescribe(libName layers viaNames devices output)
  let((port technology)
    technology = techGetTechFile(ddGetObj(libName))
    port = if(tablep(output) output outfile(output))
    unless(port error("JSON: no output file\n"))
    unwindProtect(
      progn(
        wxOjTechHeader(port technology)
        foreach(lpp layers wxOjLpp(port technology lpp))
        foreach(viaName viaNames
          wxOjViaDef(port technology viaName)
          let((viaDef)
            viaDef = techFindViaDefByName(technology viaName)
            when(viaDef~>objType == "customViaDef" && !wxOjHasData(wxOjKey(viaDef))
              error("JSON: missing custom via master %L\n" wxOjKey(viaDef)))))
        foreach(key devices wxOjDevice(port key))
        wxOjRow(port list("end")))
      unless(tablep(port) close(port)))
    t))

procedure(wxOjCatalog(libName libraries output)
  let((technology port key master)
    technology = techGetTechFile(ddGetObj(libName))
    unless(technology error("JSON: missing technology library %s\n" libName))
    port = if(tablep(output) output outfile(output))
    unless(port error("JSON: cannot open catalog output\n"))
    unwindProtect(
      progn(
        wxOjTechHeader(port technology)
        foreach(pair technology~>lps
          wxOjLpp(port technology list(pair~>layer~>name pair~>purpose)))
        foreach(defn technology~>viaDefs wxOjViaDef(port technology defn~>name))
        foreach(lib libraries
          unless(ddGetObj(lib) && techGetTechFile(ddGetObj(lib))~>libName == technology~>libName
            error("JSON: incompatible PDK library %L\n" lib))
          foreach(cell ddGetObj(lib)~>cells
            when(ddGetObj(lib cell~>name "layout")
              key = list(lib cell~>name "layout")
              if(wxOjHasData(key)
                then
                  master = wxOjReadMaster(key)
                  unless(master~>cellViewType == "maskLayout"
                    dbClose(master)
                    error("JSON: not maskLayout %L\n" key))
                  dbClose(master)
                  wxOjDevice(port key)
                else wxOjRow(port list("unavailable" key "missing or empty OA file"))))))
        wxOjRow(port list("end")))
      unless(tablep(port) close(port)))
    t))

procedure(wxOjGeometry(fig)
  let((kind)
    kind = fig~>objType
    cond(
      (kind == "rect" list("rect" fig~>bBox))
      (kind == "ellipse" list("ellipse" fig~>bBox))
      (kind == "arc" list("arc" fig~>ellipseBBox fig~>bBox))
      (kind == "donut" list("donut" fig~>xy fig~>outerRadius fig~>innerRadius))
      (kind == "line" list("line" fig~>points))
      (kind == "polygon" list("poly" fig~>points))
      (kind == "path"
        list("path" fig~>width fig~>points fig~>pathStyle
          when(fig~>pathStyle == "varExtendExtend" list(fig~>beginExt fig~>endExt))))
      (kind == "pathSeg"
        list("seg" fig~>width list(fig~>beginPt fig~>endPt)
          list(fig~>beginStyle fig~>endStyle)
          when(member("variable" list(fig~>beginStyle fig~>endStyle))
            list(fig~>beginExt fig~>endExt))))
      (kind == "label"
        list("label" fig~>xy fig~>theLabel fig~>justify fig~>orient fig~>font fig~>height))
      (t error("JSON: unsupported %L in %L\n" kind wxOjKey(fig~>cellView))))))

procedure(wxOjMasterProblem(master)
  let((marker)
    marker = car(setof(obj master~>markers obj~>severity == "error"))
    cond(
      (!master "missing master")
      (marker marker~>msg || "error marker")
      (exists(fig master~>shapes fig~>layerName == "marker" && fig~>purpose == "error")
        "PCell error figure")
      (!master~>instances && !master~>vias && !master~>mosaics &&
       !exists(fig master~>shapes !member(fig~>objType '("textDisplay" "label")) &&
               !member(fig~>layerName '("hilite" "annotate" "marker")))
        cond(
          (master~>shapes && car(master~>shapes)~>theLabel
            strcat("label only: " car(master~>shapes)~>theLabel))
          (master~>shapes "annotation only")
          (t "empty master")))
      (t nil))))

procedure(wxOjLeafProof(port master seen @optional (internal nil))
  let((child problem)
    problem = wxOjMasterProblem(master)
    when(problem && !(internal && problem == "empty master")
      error("JSON: invalid native master %L: %s\n" wxOjKey(master) problem))
    unless(seen[master]
      seen[master] = t
      wxOjRow(port list("leaf" sprintf(nil "%L" master) wxOjKey(master)
        master~>bBox master~>terminals~>name))
      foreach(fig master~>shapes
        unless(fig~>objType == "textDisplay"
          wxOjRow(port list("native" sprintf(nil "%L" master) fig~>objType
            fig~>lpp fig~>bBox fig~>points fig~>pin~>term~>name fig~>width
            fig~>pathStyle fig~>beginExt fig~>endExt fig~>theLabel))))
      foreach(inst master~>instances
        child = inst~>master
        unless(child error("JSON: unresolved native child %L\n" inst~>name))
        wxOjRow(port list("child" sprintf(nil "%L" master) sprintf(nil "%L" child)
          if(inst~>objType == "mosaic"
            list(inst~>xy inst~>tileArray inst~>rows inst~>columns inst~>uX inst~>uY)
            inst~>transform)))
        unless(seen[child] wxOjLeafProof(port child seen t)))
      foreach(via master~>vias
        child = via~>viaHeader~>master
        when(child
          wxOjRow(port list("child" sprintf(nil "%L" master) sprintf(nil "%L" child)
            list(via~>origin via~>orient 1)))
          unless(seen[child] wxOjLeafProof(port child seen)))))))

procedure(wxOjProps(obj ignore)
  let((data)
    foreach(prop obj~>prop
      unless(member(prop~>name ignore)
        unless(member(prop~>valueType '("string" "int" "float")) && !prop~>prop &&
            !prop~>enum && !prop~>range && !prop~>assocTextDisplays
          error("JSON: unsupported property %L\n" prop~>name))
        data = cons(list(prop~>name prop~>valueType prop~>value) data)))
    sort(data lambda((left right) alphalessp(car(left) car(right))))))

procedure(wxOjApplyProps(obj properties)
  foreach(prop properties
    unless(dbReplaceProp(obj car(prop) cadr(prop) caddr(prop))
      error("JSON: failed property %L\n" car(prop)))))

procedure(wxOjRodPart(part)
  unless(member(part~>type '("enclosurePath" "offsetPath" "rectangle")) && !part~>termName
      && rexMatchp("^subpart[0-9]+$" part~>name)
    error("JSON: unsupported ROD subpart %L\n" part~>name))
  list(part~>type part~>name part~>lpp part~>netName part~>choppable
    part~>beginOffset part~>endOffset part~>enclosure part~>width part~>separation
    part~>justification part~>length part~>space part~>gap part~>beginSegOffset
    part~>endSegOffset part~>diagonal))

procedure(wxOjExportRods(port cv technology)
  let((owners main properties)
    owners = makeTable("wxOjRodOwners" nil)
    foreach(obj rodGetNamedShapes(cv)
      main = obj~>dbId
      unless(main && member(main~>objType '("rect" "path" "polygon")) && obj~>name &&
          !obj~>align && !obj~>userHandleNames &&
          (!obj~>subShapes || obj~>subParts) && (!obj~>subParts || main~>objType == "path")
        error("JSON: unsupported ROD handles, relationships or master %L\n" obj~>name))
      foreach(part obj~>subParts wxOjLpp(port technology part~>lpp))
      properties = wxOjProps(main '("lxStickyNet"))
      wxOjRow(port list("rod" obj~>name main~>lpp wxOjNet(main) wxOjGeometry(main)
        foreach(mapcar part obj~>subParts wxOjRodPart(part)) rodIsMasterChoppable(obj)
        car(obj~>chopHoles) properties))
      foreach(fig cons(main obj~>subShapes)
        when(owners[fig] || fig~>pin || fig~>figGroup
          error("JSON: grouped, shared or pin ROD figure %L\n" obj~>name))
        unless(equal(properties wxOjProps(fig '("lxStickyNet")))
          error("JSON: inconsistent per-figure ROD properties %L\n" obj~>name))
        owners[fig] = obj~>name
        wxOjLpp(port technology fig~>lpp)
        wxOjRow(port list("rodProof" obj~>name fig~>lpp wxOjNet(fig) wxOjGeometry(fig) fig~>bBox
          fig~>lxStickyNet))))
    owners))

procedure(wxOjCell(port cv technology leaves visited layers viaDefs devices proofs)
  let((key id master ref external pin pinInfo omitted terms array masterKey memberships position rodOwners)
    key = wxOjKey(cv)
    id = sprintf(nil "%L" key)
    when(visited[id] == "reading" error("JSON: cycle at %L\n" key))
    unless(visited[id]
      visited[id] = "reading"
      unless(cv~>cellViewType == "maskLayout" && cv~>userUnits == "micron"
          && cv~>DBUPerUU == techGetDBUPerUU(technology "maskLayout")
          && techGetTechFile(cv)~>libName == technology~>libName
        error("JSON: incompatible technology, units or view type in %L\n" key))
      when(dbIsCellViewModified(cv) && !(tablep(port) && port["editing"] == cv)
        error("JSON: unsaved edits in %L\n" key))
      when(cv~>routes || cv~>guides || cv~>rows || cv~>clusters || cv~>gCellPatterns ||
          cv~>sitePattern || cv~>widthSpacingSnapPatternDefs || cv~>viaVariants ||
          cv~>trackPatterns || cv~>groups || cv~>constraintGroups || cv~>prBoundary~>coreBoxSpec
        error("JSON: unsupported routing, boundary or grouping object in %L\n" key))
      wxOjRow(port list("cell" key cv~>bBox))
      when(cv~>prop wxOjRow(port list("properties" wxOjProps(cv '("instance#")))))
      memberships = makeTable("wxOjMembership" nil)
      foreach(group cv~>figGroups
        unless(group~>name && group~>type == "none" && !group~>figGroup && group~>figs
          error("JSON: unsupported nested, typed or anonymous figure group in %L\n" key))
        wxOjRow(port list("group" group~>name group~>origin group~>orient group~>ordered))
        position = 0
        foreach(memberFig group~>figs
          unless(member(memberFig~>objType '("rect" "path" "pathSeg" "polygon" "ellipse"
              "label" "arc" "donut" "line" "inst" "stdVia" "customVia"))
            error("JSON: unsupported group member in %L\n" key))
          memberships[memberFig] = list(group~>name when(group~>ordered position))
          position = position + 1))
      foreach(marker cv~>markers
        when(marker~>objects error("JSON: object-linked marker in %L\n" key))
        wxOjRow(port list("marker" marker~>points marker~>msg marker~>tool marker~>isVisible
          marker~>isClosed marker~>severity marker~>shortMsg marker~>deleteWhen)))
      foreach(block cv~>blockages
        when(block~>owner || block~>isSoft || block~>isPushedDown || block~>allowPGNet ||
            block~>spacing || block~>effectiveWidth || block~>density != 0.0
          error("JSON: non-default blockage in %L\n" key))
        when(block~>layer
          wxOjLpp(port technology list(block~>layer "drawing")))
        wxOjRow(port list("blockage" block~>type block~>points block~>layer)))
      foreach(boundary append(cv~>areaBoundaries list(cv~>prBoundary cv~>snapBoundary))
        when(boundary
          wxOjRow(port list("boundary" boundary~>objType boundary~>points boundary~>edgeNames
            boundary~>name))))
      foreach(net cv~>nets
        wxOjCheckProps(net nil)
        when(net~>numBits > 1 || net~>parent || setof(alias net~>aliases alias != net~>name)
          error("JSON: unsupported bus/alias net %L in %L\n" net~>name key))
        wxOjRow(port list("net" net~>name net~>sigType)))
      foreach(term cv~>terminals
        wxOjCheckProps(term nil)
        when(term~>numBits > 1 || term~>mustJoinTerms
          error("JSON: unsupported bus/mustJoin terminal %L in %L\n" term~>name key))
        foreach(pin term~>pins
          wxOjCheckProps(pin nil)
          unless(pin~>figs && forall(pinFig pin~>figs member(pinFig cv~>shapes))
            error("JSON: pin without supported figures in %L\n" key)))
        wxOjRow(port list("term" term~>name wxOjNet(term) term~>direction)))
      omitted = 0
      rodOwners = wxOjExportRods(port cv technology)
      foreach(fig setof(shape cv~>shapes !rodOwners[shape])
        wxOjCheckProps(fig nil)
        when(isCallable('rodGetObj) && rodGetObj(fig)
          error("JSON: ROD/MPP shape requires native reconstruction in %L\n" key))
        if(fig~>objType == "textDisplay"
          then
            if(fig~>associate == fig~>owner && fig~>assocType == "attrAssocType" &&
               member(fig~>owner~>objType '("net" "term" "inst"))
              then
                wxOjLpp(port technology fig~>lpp)
                wxOjRow(port list("display" fig~>lpp fig~>owner~>objType fig~>owner~>name
                  fig~>text fig~>xy fig~>justify fig~>orient fig~>font fig~>height fig~>isDrafted
                  fig~>isOverbar fig~>isVisible fig~>isNameVisible fig~>isValueVisible))
              else omitted = omitted + 1)
          else
            unless(layers[fig~>lpp]
              wxOjLpp(port technology fig~>lpp)
              layers[fig~>lpp] = t)
            pin = fig~>pin
            pinInfo = when(pin list(pin~>term~>name pin~>name))
            wxOjRow(port list("fig" fig~>lpp wxOjNet(fig) wxOjGeometry(fig) pinInfo memberships[fig]))))
      when(omitted > 0 wxOjRow(port list("omitted" omitted)))
      foreach(via cv~>vias
        wxOjCheckProps(via nil)
        ref = via~>viaHeader~>viaDef~>name
        unless(viaDefs[ref]
          wxOjViaDef(port technology ref)
          viaDefs[ref] = t)
        master = via~>viaHeader~>master
        unless(master error("JSON: unresolved via %L\n" ref))
        wxOjRow(port list("via" ref via~>origin via~>orient wxOjNet(via)
          via~>viaHeader~>overrideParams sprintf(nil "%L" master) via~>bBox memberships[via]))
        wxOjLeafProof(port master proofs))
      foreach(inst append(setof(obj cv~>instances obj~>objType != "mosaic") cv~>mosaics)
        unless(inst~>objType == "mosaicInst"
          master = inst~>master
          ref = wxOjKey(inst)
          unless(master error("JSON: missing master %L\n" ref))
          wxOjCheckProps(inst master~>parameters~>value~>name)
          foreach(link inst~>instTerms wxOjCheckProps(link nil))
          array = nil
          if(inst~>objType == "mosaic"
            then
              unless(inst~>mosaicType == "simple" && inst~>rows && inst~>columns && length(inst~>tileArray) == 1
                error("JSON: unsupported complex mosaic %L\n" inst~>name))
              array = list(inst~>rows inst~>columns inst~>uY inst~>uX)
            else
              unless(inst~>objType == "inst" && inst~>numInst == 1 && inst~>mag == 1
                error("JSON: unsupported instance %L in %L\n" inst~>name key)))
          external = master~>superMaster || master~>parameters ||
            inst~>libName == technology~>libName || member(inst~>libName leaves)
          when(external
            masterKey = sprintf(nil "%L" ref)
            unless(devices[masterKey]
              wxOjDevice(port ref)
              devices[masterKey] = t)
            wxOjLeafProof(port master proofs))
          terms = foreach(mapcar link inst~>instTerms list(link~>name wxOjNet(link)))
          wxOjRow(port list("inst" inst~>name ref inst~>xy
            if(array car(inst~>tileArray) inst~>orient) array terms
            when(external wxOjParams(master)) inst~>physOnly
            when(external sprintf(nil "%L" master)) master~>terminals~>name inst~>bBox memberships[inst]))
          unless(external
            wxOjCell(port master technology leaves visited layers viaDefs devices proofs)
            wxOjRow(port list("resume" key)))))
      visited[id] = "done")))

procedure(wxOjExport(key leaves output)
  let((cv port technology failure borrowed lib)
    lib = ddGetObj(car(key))
    borrowed = when(lib dbFindOpenCellView(lib cadr(key) caddr(key)))
    cv = borrowed || wxOjReadMaster(key)
    unless(equal(key wxOjKey(cv)) error("JSON: open view does not match %L\n" key))
    unless(errset(
      progn(
        technology = techGetTechFile(cv)
        when(cv~>superMaster || cv~>parameters || cv~>libName == technology~>libName
          error("JSON: choose a design top, not a PDK master\n"))
        port = if(tablep(output) output outfile(output))
        unless(port error("JSON: cannot create export file\n"))
        wxOjTechHeader(port technology)
        wxOjCell(port cv technology leaves makeTable("wxOjVisit" nil)
          makeTable("wxOjLpp" nil) makeTable("wxOjVias" nil)
          makeTable("wxOjDevices" nil) makeTable("wxOjProof" nil))
        wxOjRow(port list("end"))) nil)
      failure = errset.errset)
    when(port && !tablep(port) close(port))
    unless(borrowed dbClose(cv))
    when(failure error("JSON export failed: %L\n" failure))
    t))

procedure(wxOjFreeTarget(key)
  let((lib)
    lib = ddGetObj(car(key))
    unless(lib error("JSON: unknown target library %L\n" car(key)))
    when(ddGetObj(car(key) cadr(key) caddr(key)) ||
        dbFindOpenCellView(lib cadr(key) caddr(key))
      error("JSON: existing or open target %L\n" key))))

procedure(wxOjCheckOpenFiles()
  foreach(win hiGetWindowList()
    let((cv)
      cv = wxOjLayoutForWindow(win)
      when(cv && cv~>fileName && !isFile(cv~>fileName)
        error("JSON: open layout %L has no backing file. Export it to a safe path before writing OA.\n"
          wxOjKey(cv))))))

procedure(wxOjStamp(key)
  let((lib view cv stamp)
    lib = ddGetObj(car(key))
    view = ddGetObj(car(key) cadr(key) caddr(key))
    unless(lib && view && view~>isWritable && !dbFindOpenCellView(lib cadr(key) caddr(key))
      error("JSON: update requires an existing writable closed view %L\n" key))
    cv = wxOjReadMaster(key)
    unwindProtect(
      when(cv~>cellViewType == "maskLayout" && !cv~>superMaster && !cv~>parameters &&
           cv~>mode == "r" && !dbIsCellViewModified(cv) &&
           techGetTechFile(cv)~>libName != car(key)
        stamp = sprintf(nil "%L" list(dbGetCellViewCounter(cv) view~>lastModify
          view~>files~>lastModify techGetTechFile(cv)~>libName)))
      dbClose(cv))
    unless(stamp error("JSON: not a saved design layout %L\n" key))
    stamp))

procedure(wxOjCopy(source target overwrite)
  let((cv copy)
    cv = wxOjReadMaster(source)
    unwindProtect(
      when(!dbIsCellViewModified(cv) && cv~>cellViewType == "maskLayout" &&
          techGetTechFile(cv)~>libName == techGetTechFile(ddGetObj(car(target)))~>libName
        copy = dbCopyCellView(cv car(target) cadr(target) caddr(target) nil nil overwrite))
      dbClose(cv))
    unless(copy error("JSON: copy failed %L -> %L\n" source target))
    dbClose(copy)
    t))

procedure(wxOjBackup(key backup stamp)
  wxOjFreeTarget(backup)
  unless(wxOjStamp(key) == stamp error("JSON: target changed before backup\n"))
  wxOjCopy(key backup nil))

procedure(wxOjPublish(source target stamp sourceStamp)
  unless(wxOjStamp(source) == sourceStamp && wxOjStamp(target) == stamp
    error("JSON: source or target changed before publish\n"))
  wxOjCopy(source target t)
  wxOjStamp(target))

procedure(wxOjNetByName(nets netName)
  when(netName
    unless(nets[netName] error("JSON: missing net %L\n" netName))
    nets[netName]))

procedure(wxOjDraw(cv nets record pins)
  let((kind lpp net data fig pinInfo term pin pinId style)
    lpp = car(record)
    net = wxOjNetByName(nets cadr(record))
    data = caddr(record)
    pinInfo = cadddr(record)
    kind = car(data)
    cond(
      (kind == "rect" fig = dbCreateRect(cv lpp cadr(data)))
      (kind == "ellipse" fig = dbCreateEllipse(cv lpp cadr(data)))
      (kind == "arc" fig = dbCreateArc(cv lpp cadr(data) caddr(data)))
      (kind == "donut" fig = dbCreateDonut(cv lpp cadr(data) caddr(data) cadddr(data)))
      (kind == "line" fig = dbCreateLine(cv lpp cadr(data)))
      (kind == "poly" fig = dbCreatePolygon(cv lpp cadr(data)))
      (kind == "path"
        fig = dbCreatePath(cv lpp caddr(data) cadr(data) cadddr(data))
        when(fig && nth(4 data)
          fig~>beginExt = car(nth(4 data))
          fig~>endExt = cadr(nth(4 data))))
      (kind == "seg"
        style = cadddr(data)
        fig = apply('dbCreatePathSeg append(list(cv lpp car(caddr(data)) cadr(caddr(data))
          cadr(data) car(style) cadr(style)) cddddr(data))))
      (kind == "label"
        fig = dbCreateLabel(cv lpp cadr(data) caddr(data) cadddr(data)
          nth(4 data) nth(5 data) nth(6 data))))
    unless(fig error("JSON: failed drawing %L\n" record))
    when(net && !pinInfo dbAddFigToNet(fig net))
    when(pinInfo
      term = dbFindTermByName(cv car(pinInfo))
      unless(term && term~>net == net error("JSON: invalid pin %L\n" pinInfo))
      pinId = sprintf(nil "%L" pinInfo)
      pin = pins[pinId]
      if(pin
        then dbAddFigToPin(pin fig)
        else
          pin = dbCreatePin(net fig cadr(pinInfo) term)
          pins[pinId] = pin)
      unless(pin && fig~>pin == pin error("JSON: failed pin %L\n" pinInfo)))
    when(net && fig~>net != net error("JSON: shape net mismatch\n"))
    fig))

procedure(wxOjDrawRod(cv nets record)
  let((rodName drawing lpp net data obj enc offset rect args style)
    rodName = car(record)
    drawing = cadr(record)
    lpp = car(drawing)
    net = wxOjNetByName(nets cadr(drawing))
    data = caddr(drawing)
    foreach(part caddr(record)
      wxOjNetByName(nets nth(3 part))
      args = list(?layer nth(2 part) ?netName nth(3 part) ?choppable nth(4 part)
        ?beginOffset nth(5 part) ?endOffset nth(6 part))
      if(car(part) == "enclosurePath"
        then enc = cons(append(args list(?enclosure nth(7 part))) enc)
        else
          args = append(args list(?width nth(8 part) ?sep nth(9 part) ?justification nth(10 part)))
          if(car(part) == "offsetPath"
            then offset = cons(args offset)
            else rect = cons(append(args list(?length nth(11 part) ?space nth(12 part)
              ?gap nth(13 part) ?beginSegOffset nth(14 part) ?endSegOffset nth(15 part)
              ?diagonal nth(16 part))) rect))))
    case(car(data)
      ("rect" obj = rodCreateRect(?cvId cv ?name rodName ?layer lpp ?bBox cadr(data) ?netName net~>name))
      ("poly" obj = rodCreatePolygon(?cvId cv ?name rodName ?layer lpp ?pts cadr(data) ?netName net~>name))
      ("path"
        style = case(cadddr(data)
          ("truncateExtend" "truncate") ("extendExtend" "extend")
          ("roundRound" "round") ("varExtendExtend" "variable"))
        obj = rodCreatePath(?cvId cv ?name rodName ?layer lpp ?width cadr(data) ?pts caddr(data)
          ?choppable cadddr(record)
          ?endType style ?beginExt car(nth(4 data)) ?endExt cadr(nth(4 data)) ?netName net~>name
          ?encSubPath reverse(enc) ?offsetSubPath reverse(offset) ?subRect reverse(rect))))
    unless(obj && obj~>name == rodName && obj~>dbId~>net == net
      error("JSON: failed ROD creation %L: %L / %L / %L\n" rodName obj obj~>name obj~>dbId~>net~>name))
    foreach(hole nth(4 record)
      unless(rodAddMPPChopHole(obj hole) error("JSON: cannot chop %L\n" rodName)))
    foreach(fig cons(obj~>dbId obj~>subShapes) wxOjApplyProps(fig nth(5 record)))
    obj))

procedure(wxOjMakeInst(cv nets record)
  let((instName key origin rotation array params physical inst master term net link expected)
    instName = car(record)
    key = cadr(record)
    origin = caddr(record)
    rotation = cadddr(record)
    array = nth(4 record)
    params = nth(5 record)
    physical = nth(6 record)
    if(array
      then
        master = wxOjReadMaster(key)
        unwindProtect(
          if(params
            then inst = dbCreateParamSimpleMosaic(cv master instName origin rotation
              car(array) cadr(array) caddr(array) cadddr(array) params)
            else inst = dbCreateSimpleMosaic(cv master instName origin rotation
              car(array) cadr(array) caddr(array) cadddr(array)))
          dbClose(master))
      else
        if(params
          then inst = dbCreateParamInstByMasterName(cv car(key) cadr(key) caddr(key)
            instName origin rotation 1 params physical)
          else inst = dbCreateInstByMasterName(cv car(key) cadr(key) caddr(key)
            instName origin rotation 1 physical)))
    unless(inst && inst~>name == instName && equal(wxOjKey(inst) key)
      error("JSON: wrong or missing instance %L %L\n" instName key))
    when(nth(9 record) && wxOjMasterProblem(inst~>master)
      error("JSON: PDK instance %L: %L\n" instName wxOjMasterProblem(inst~>master)))
    expected = nth(8 record)
    unless(length(inst~>master~>terminals) == length(expected) &&
        forall(portName expected dbFindTermByName(inst~>master portName))
      error("JSON: evaluated master terminal set changed for %L\n" instName))
    foreach(pair nth(7 record)
      term = dbFindTermByName(inst~>master car(pair))
      unless(term error("JSON: master terminal not found %L/%L\n" instName car(pair)))
      net = wxOjNetByName(nets cadr(pair))
      link = dbCreateInstTerm(net inst term)
      unless(link && link~>term == term && link~>net == net
        error("JSON: instTerm mismatch %L/%L\n" instName car(pair))))
    unless(length(inst~>instTerms) == length(nth(7 record))
      error("JSON: instTerm count changed for %L\n" instName))
    inst))

procedure(wxOjCreate(key records)
  let((cv nets net pins technology defn via term row failure owner members group objects)
    wxOjFreeTarget(key)
    cv = dbOpenCellViewByType(car(key) cadr(key) caddr(key) "maskLayout" "a")
    unless(cv error("JSON: cannot create %L\n" key))
    unless(errset(
      progn(
        nets = makeTable("wxOjNets" nil)
        pins = makeTable("wxOjPins" nil)
        members = makeTable("wxOjGroupMembers" nil)
        technology = techGetTechFile(cv)
        foreach(record records
          row = cdr(record)
          case(car(record)
            ("properties" wxOjApplyProps(cv car(row)))
            ("net"
              net = dbMakeNet(cv car(row))
              unless(net error("JSON: failed net %L\n" car(row)))
              when(cadr(row) != net~>sigType net~>sigType = cadr(row))
              nets[car(row)] = net)
            ("term"
              net = wxOjNetByName(nets cadr(row))
              term = dbCreateTerm(net car(row) caddr(row))
              unless(term && term~>net == net error("JSON: failed terminal %L\n" row)))
            ("fig" members[car(last(row))] = wxOjDraw(cv nets row pins))
            ("rod" wxOjDrawRod(cv nets row))
            ("marker"
              unless(apply('dbCreateMarker append(list(cv cadr(row) caddr(row) car(row) nil) cdddr(row)))
                error("JSON: failed marker\n")))
            ("group"
              group = dbCreateFigGroup(cv car(row) cadddr(row) cadr(row) caddr(row))
              unless(group error("JSON: failed group %L\n" car(row)))
              objects = nth(4 row)
              foreach(objId objects
                unless(members[objId] && dbAddFigToFigGroup(group members[objId])
                  error("JSON: group member unavailable in %L\n" car(row)))))
            ("display"
              owner = case(cadr(row)
                ("term" dbFindTermByName(cv caddr(row)))
                ("net" wxOjNetByName(nets caddr(row)))
                ("inst" dbFindAnyInstByName(cv caddr(row))))
              unless(owner && apply('dbCreateTextDisplay
                  append(list(owner owner car(row) t) append(cddddr(row) list(cadddr(row)))))
                error("JSON: failed textDisplay %L\n" row)))
            ("blockage"
              unless(if(caddr(row)
                dbCreateLayerBlockage(cv caddr(row) car(row) cadr(row))
                dbCreateAreaBlockage(cv cadr(row)))
                error("JSON: failed blockage %L\n" row)))
            ("boundary"
              unless(case(car(row)
                ("PRBoundary" dbCreatePRBoundary(cv cadr(row) caddr(row)))
                ("snapBoundary" dbCreateSnapBoundary(cv cadr(row) caddr(row)))
                ("areaBoundary" dbCreateAreaBoundary(cv cadr(row) cadddr(row) caddr(row))))
                error("JSON: boundary creation failed %L\n" row)))
            ("via"
              defn = techFindViaDefByName(technology car(row))
              unless(defn error("JSON: invalid viaDef %L\n" car(row)))
              via = dbCreateVia(cv defn cadr(row) caddr(row) nth(4 row))
              unless(via error("JSON: failed via %L\n" row))
              when(wxOjMasterProblem(via~>viaHeader~>master)
                error("JSON: failed via evaluation %L\n" car(row)))
              net = wxOjNetByName(nets cadddr(row))
              when(net dbAddFigToNet(via net))
              members[car(last(row))] = via
              unless(via~>net == net error("JSON: via net mismatch\n")))
            ("inst" members[car(last(row))] = wxOjMakeInst(cv nets row))
            (t error("JSON: unknown data row %L\n" car(record)))))
        unless(dbSave(cv) error("JSON: save failed %L\n" key))) nil)
      failure = errset.errset)
    dbClose(cv)
    when(failure error("JSON: create %L failed: %L\n" key failure))
    t))

procedure(wxOjImport(input)
  let((port header targets records row key count technology failure)
    port = infile(input)
    unless(port error("JSON: missing transport data\n"))
    unless(errset(
      progn(
        header = car(lineread(port))
        unless(car(header) == "oa-create/1" error("JSON: invalid transport\n"))
        targets = cadddr(header)
        count = 0
        foreach(target targets
          wxOjFreeTarget(target)
          technology = techGetTechFile(ddGetObj(car(target)))
          unless(technology~>libName == cadr(header) &&
              techGetDBUPerUU(technology "maskLayout") == caddr(header)
            error("JSON: target technology mismatch %L\n" target)))
        while(listp(row = lineread(port)) && row
          row = car(row)
          case(car(row)
            ("cell"
              unless(!key && equal(cadr(row) nth(count targets))
                error("JSON: unexpected cell\n"))
              key = cadr(row))
            ("save"
              unless(key && length(records) == cadr(row)
                error("JSON: truncated cell data\n"))
              wxOjCreate(key reverse(records))
              count = count + 1
              key = nil
              records = nil)
            (t records = cons(row records))))
        unless(!key && count == length(targets) error("JSON: incomplete input\n"))) nil)
      failure = errset.errset)
    close(port)
    when(failure error("JSON: import stopped after %L cells: %L\n" count failure))
    count))

procedure(wxOjObj()
  makeTable("wxOjObject" nil))

procedure(wxOjBool(flag)
  if(flag t 'wxOjFalse))

procedure(wxOjArray(items)
  if(items items 'wxOjEmpty))

procedure(wxOjItems(items)
  if(items == 'wxOjEmpty nil items))

procedure(wxOjKeys(obj)
  when(obj
    unless(tablep(obj) error("JSON: expected object\n"))
    sort(obj->? 'alphalessp)))

procedure(wxOjFields(keys values)
  let((obj)
    unless(length(keys) == length(values) error("JSON: missing fields %L\n" keys))
    obj = wxOjObj()
    foreach((key value) keys values obj[key] = value)
    obj))

procedure(wxOjMapPut(obj key value)
  when(member(key obj->?) error("JSON: duplicate %L\n" key))
  obj[key] = value)

procedure(wxOjDict(obj key)
  unless(obj[key] obj[key] = wxOjObj())
  obj[key])

procedure(wxOjRaw(value)
  cond(
    (value == 'wxOjEmpty || value == 'wxOjFalse nil)
    (listp(value) foreach(mapcar entry value wxOjRaw(entry)))
    (tablep(value) error("JSON: unexpected nested object\n"))
    (t value)))

procedure(wxOjReadChar(state)
  let((chr)
    chr = getc(state[0])
    state[1] = if(chr charToInt(chr) -1)
    state[2] = state[2] + 1
    state[1]))

procedure(wxOjSpace(state)
  while(memq(state[1] '(32 9 10 13)) wxOjReadChar(state))
  state[1])

procedure(wxOjHex4(state)
  let((num byte)
    num = 0
    for(idx 1 4
      byte = wxOjReadChar(state)
      num = 16*num + cond(
        (byte >= 48 && byte <= 57 byte-48)
        (byte >= 65 && byte <= 70 byte-55)
        (byte >= 97 && byte <= 102 byte-87)
        (t error("JSON: invalid Unicode escape at %d\n" state[2]))))
    num))

procedure(wxOjByte(symbol stream)
  fprintf(stream "%s" get_pname(symbol)))

procedure(wxOjUnicode(state stream)
  let((code low)
    code = wxOjHex4(state)
    when(code >= 55296 && code <= 56319
      unless(wxOjReadChar(state) == 92 && wxOjReadChar(state) == 117
        error("JSON: missing surrogate\n"))
      low = wxOjHex4(state)
      unless(low >= 56320 && low <= 57343 error("JSON: bad surrogate\n"))
      code = 65536 + (code-55296)*1024 + low-56320)
    when(code == 0 || code >= 55296 && code <= 57343
      error("JSON: invalid character\n"))
    cond(
      (code < 128 wxOjByte(intToChar(code) stream))
      (code < 2048
        wxOjByte(intToChar(192+code/64) stream)
        wxOjByte(intToChar(128+band(code 63)) stream))
      (t
        if(code < 65536
          then wxOjByte(intToChar(224+code/4096) stream)
          else wxOjByte(intToChar(240+code/262144) stream)
            wxOjByte(intToChar(128+band(code/4096 63)) stream))
        wxOjByte(intToChar(128+band(code/64 63)) stream)
        wxOjByte(intToChar(128+band(code 63)) stream)))))

procedure(wxOjString(state)
  let((stream byte escaped)
    stream = outstring()
    unwindProtect(
      progn(
        unless(state[1] == 34 error("JSON: expected string at %d\n" state[2]))
        while((byte = wxOjReadChar(state)) != 34
          when(byte < 32 error("JSON: unterminated string or control byte at %d\n" state[2]))
          if(byte == 92
            then
              escaped = wxOjReadChar(state)
              if(escaped == 117
                then wxOjUnicode(state stream)
                else wxOjByte(intToChar(case(escaped
                  ((34 47 92) escaped) (98 8) (102 12) (110 10) (114 13) (116 9)
                  (t error("JSON: invalid escape at %d\n" state[2])))) stream))
            else wxOjByte(intToChar(byte) stream)))
        wxOjReadChar(state)
        getOutstring(stream))
      close(stream))))

procedure(wxOjAtom(state)
  let((word number)
    word = ""
    while(state[1] >= 0 && !memq(state[1] '(44 93 125 32 10 9 13))
      when(strlen(word) >= 80 error("JSON: oversize literal\n"))
      word = strcat(word get_pname(intToChar(state[1])))
      wxOjReadChar(state))
    case(word
      ("null" nil)
      ("true" t)
      ("false" 'wxOjFalse)
      (t
        unless(pcreMatchp("^-?(0|[1-9][0-9]*)([.][0-9]+)?([Ee][+-]?[0-9]+)?$" word)
          error("JSON: invalid literal %L at %d\n" word state[2]))
        if(pcreMatchp("[.Ee]" word)
          then
            number = atof(word)
            unless(pcreMatchp("^-?[0-9]" sprintf(nil "%g" number)) error("JSON: invalid real\n"))
          else
            number = atoi(word)
            unless(word == "-0" || sprintf(nil "%d" number) == word
              error("JSON: out of range integer %s\n" word)))
        number))))

procedure(wxOjValue(state depth)
  let((byte obj key values)
    when(depth > 128 error("JSON: excessive nesting\n"))
    byte = wxOjSpace(state)
    case(byte
      (34 wxOjString(state))
      (123
        obj = wxOjObj()
        wxOjReadChar(state)
        unless(wxOjSpace(state) == 125
          while(state[1] != 125
            key = wxOjString(state)
            unless(wxOjSpace(state) == 58 error("JSON: missing colon at %d\n" state[2]))
            wxOjReadChar(state)
            wxOjMapPut(obj key wxOjValue(state depth+1))
            case(wxOjSpace(state)
              (44 wxOjReadChar(state)
                unless(wxOjSpace(state) == 34 error("JSON: missing key at %d\n" state[2])))
              (125 t)
              (t error("JSON: expected , or } at %d\n" state[2])))))
        wxOjReadChar(state)
        obj)
      (91
        wxOjReadChar(state)
        unless(wxOjSpace(state) == 93
          while(state[1] != 93
            values = cons(wxOjValue(state depth+1) values)
            case(wxOjSpace(state)
              (44 wxOjReadChar(state)
                when(wxOjSpace(state) == 93 error("JSON: trailing comma\n")))
              (93 t)
              (t error("JSON: expected , or ] at %d\n" state[2])))))
        wxOjReadChar(state)
        wxOjArray(reverse(values)))
      (t wxOjAtom(state)))))

procedure(wxOjParse(port)
  let((state result)
    unless(port error("JSON: cannot open input\n"))
    unwindProtect(
      progn(
        state = makeVector(3)
        state[0] = port
        state[2] = 0
        when(wxOjReadChar(state) == 239
          unless(wxOjReadChar(state) == 187 && wxOjReadChar(state) == 191
            error("JSON: invalid BOM\n"))
          wxOjReadChar(state))
        result = wxOjValue(state 0)
        unless(wxOjSpace(state) == -1 error("JSON: extra data at %d\n" state[2]))
        result)
      close(port))))

procedure(wxOjReal(value)
  let((digits text)
    digits = 1
    text = sprintf(nil "%.1g" value)
    while(digits < 17 && atof(text) != value
      digits = digits + 1
      text = sprintf(nil sprintf(nil "%%.%dg" digits) value))
    unless(pcreMatchp("^-?[0-9]" text) error("JSON: invalid real\n"))
    if(value == floor(value) && abs(value) < 1.0e16
      sprintf(nil "%.0f" value)
      text)))

procedure(wxOjPrint(port value)
  let((sep)
    cond(
      (value == 'wxOjFalse fprintf(port "false"))
      (value == 'wxOjEmpty fprintf(port "[]"))
      (tablep(value)
        fprintf(port "{")
        sep = ""
        foreach(key wxOjKeys(value)
          fprintf(port "%s%L:" sep key)
          wxOjPrint(port value[key])
          sep = ",")
        fprintf(port "}"))
      (value && listp(value)
        fprintf(port "[")
        sep = ""
        foreach(entry value
          fprintf(port "%s" sep)
          wxOjPrint(port entry)
          sep = ",")
        fprintf(port "]"))
      (floatp(value) fprintf(port "%s" wxOjReal(value)))
      (t wxOjWrite(port value)))))

procedure(wxOjText(value)
  let((port)
    port = outstring()
    unwindProtect(progn(wxOjPrint(port value) getOutstring(port)) close(port))))

procedure(wxOjPrintLayout(port doc)
  let((cell records separator fieldSep rowSep)
    fprintf(port "{\n")
    foreach(key '("format" "library" "top" "technology" "dbuPerMicron" "technologySha256")
      fprintf(port "  %L: " key)
      wxOjPrint(port doc[key])
      fprintf(port ",\n"))
    fprintf(port "  \"cells\": {")
    separator = ""
    foreach(ref cons(doc["top"] remove(doc["top"] wxOjKeys(doc["cells"])))
      cell = doc["cells"][ref]
      fprintf(port "%s\n    %L: {" separator ref)
      fieldSep = ""
      foreach(field wxOjKeys(cell)
        records = cell[field]
        fprintf(port "%s\n      %L: " fieldSep field)
        rowSep = ""
        if(tablep(records)
          then
            fprintf(port "{")
            foreach(key wxOjKeys(records)
              fprintf(port "%s\n        %L: " rowSep key)
              wxOjPrint(port records[key])
              rowSep = ",")
            fprintf(port "\n      }")
          else
            fprintf(port "[")
            foreach(item wxOjItems(records)
              fprintf(port "%s\n        " rowSep)
              wxOjPrint(port item)
              rowSep = ",")
            fprintf(port "\n      ]"))
        fieldSep = ",")
      fprintf(port "\n    }")
      separator = ",")
    fprintf(port "\n  }\n}")))

procedure(wxOjSave(file value)
  let((port temp)
    when(isFile(file) error("JSON: refusing to overwrite %s\n" file))
    temp = makeTempFileName(strcat(file ".tmp"))
    port = outfile(temp)
    unless(port error("JSON: cannot write %s\n" file))
    unwindProtect(
      progn(
        if(value["format"] == "oa-layout/1"
          wxOjPrintLayout(port value)
          wxOjPrint(port value))
        fprintf(port "\n")
        unless(close(port) error("JSON: write failed\n"))
        port = nil
        unless(!isFile(file) && renameFile(temp file)
          error("JSON: failed to publish %s\n" file))
        file)
      progn(when(port close(port)) when(isFile(temp) deleteFile(temp))))))

procedure(wxOjRotate(word count)
  bor(lsh(word -count) lsh(word 32-count)))

procedure(wxOjSha256(text)
  let((constants hash words size padded offset byte word wordA wordB first second
       regA regB regC regD regE regF regG regH result)
    constants = vector(
      0x428a2f98 0x71374491 0xb5c0fbcf 0xe9b5dba5 0x3956c25b 0x59f111f1 0x923f82a4 0xab1c5ed5
      0xd807aa98 0x12835b01 0x243185be 0x550c7dc3 0x72be5d74 0x80deb1fe 0x9bdc06a7 0xc19bf174
      0xe49b69c1 0xefbe4786 0x0fc19dc6 0x240ca1cc 0x2de92c6f 0x4a7484aa 0x5cb0a9dc 0x76f988da
      0x983e5152 0xa831c66d 0xb00327c8 0xbf597fc7 0xc6e00bf3 0xd5a79147 0x06ca6351 0x14292967
      0x27b70a85 0x2e1b2138 0x4d2c6dfc 0x53380d13 0x650a7354 0x766a0abb 0x81c2c92e 0x92722c85
      0xa2bfe8a1 0xa81a664b 0xc24b8b70 0xc76c51a3 0xd192e819 0xd6990624 0xf40e3585 0x106aa070
      0x19a4c116 0x1e376c08 0x2748774c 0x34b0bcb5 0x391c0cb3 0x4ed8aa4a 0x5b9cca4f 0x682e6ff3
      0x748f82ee 0x78a5636f 0x84c87814 0x8cc70208 0x90befffa 0xa4506ceb 0xbef9a3f7 0xc67178f2)
    hash = vector(0x6a09e667 0xbb67ae85 0x3c6ef372 0xa54ff53a
                  0x510e527f 0x9b05688c 0x1f83d9ab 0x5be0cd19)
    words = makeVector(64)
    size = strlen(text)
    unless(size < 268435456 error("JSON: contract too large\n"))
    padded = ((size+72)/64)*64
    offset = 0
    while(offset < padded
      for(idx 0 15
        word = 0
        for(num 0 3
          byte = cond(
            (offset < size charToInt(getchar(text offset+1)))
            (offset == size 128)
            (offset >= padded-4 band(255 lsh(size*8 (offset+1-padded)*8)))
            (t 0))
          offset = offset + 1
          word = bor(lsh(word 8) byte))
        words[idx] = word)
      for(idx 16 63
        wordA = words[idx-15]
        wordB = words[idx-2]
        words[idx] = plus(words[idx-16] words[idx-7]
          bxor(wxOjRotate(wordA 7) wxOjRotate(wordA 18) lsh(wordA -3))
          bxor(wxOjRotate(wordB 17) wxOjRotate(wordB 19) lsh(wordB -10))))
      regA = hash[0] regB = hash[1] regC = hash[2] regD = hash[3]
      regE = hash[4] regF = hash[5] regG = hash[6] regH = hash[7]
      for(idx 0 63
        first = plus(regH words[idx] constants[idx]
          bxor(wxOjRotate(regE 6) wxOjRotate(regE 11) wxOjRotate(regE 25))
          bxor(band(regE regF) band(bnot(regE) regG)))
        second = plus(bxor(wxOjRotate(regA 2) wxOjRotate(regA 13) wxOjRotate(regA 22))
          bxor(band(regA regB) band(regB regC) band(regC regA)))
        regH = regG regG = regF regF = regE regE = regD + first
        regD = regC regC = regB regB = regA regA = first + second)
      hash[0] = hash[0]+regA hash[1] = hash[1]+regB hash[2] = hash[2]+regC hash[3] = hash[3]+regD
      hash[4] = hash[4]+regE hash[5] = hash[5]+regF hash[6] = hash[6]+regG hash[7] = hash[7]+regH)
    result = ""
    for(idx 0 7 result = strcat(result sprintf(nil "%08x" hash[idx])))
    result))

procedure(wxOjSafeName(value)
  unless(stringp(value) && strlen(value) > 0 && !pcreMatchp("[[:cntrl:]]" value)
    error("JSON: bad name %L\n" value))
  value)

procedure(wxOjMasterId(key library)
  unless(length(key) == 3 && forall(part key wxOjSafeName(part) && !index(part "/") &&
      !index(part "\\") && !member(part '("." "..")) && strncmp(part "pdk:" 4) != 0)
    error("JSON: invalid master %L\n" key))
  if(car(key) == library && caddr(key) == "layout" cadr(key) buildString(key "/")))

procedure(wxOjMasterKey(ref library)
  let((key)
    key = if(index(wxOjSafeName(ref) "/") parseString(ref "/") list(library ref "layout"))
    unless(wxOjMasterId(key library) == ref error("JSON: ambiguous master %L\n" ref))
    key))

procedure(wxOjLayerId(pair)
  unless(length(pair) == 2 && forall(elem pair wxOjSafeName(elem) && !index(elem ":"))
    error("JSON: invalid LPP %L\n" pair))
  if(cadr(pair) == "drawing" car(pair) buildString(pair ":")))

procedure(wxOjLayerPair(alias)
  let((pair)
    pair = if(index(alias ":") parseString(alias ":") list(alias "drawing"))
    unless(wxOjLayerId(pair) == alias error("JSON: invalid LPP alias %L\n" alias))
    pair))

procedure(wxOjDbu(value scale)
  let((scaled)
    if(listp(value)
      then foreach(mapcar entry value wxOjDbu(entry scale))
      else
        scaled = value * scale
        unless(abs(scaled) < 2147483647 && abs(scaled-round(scaled)) < 0.00001
          error("JSON: non-DBU geometry %L\n" value))
        round(scaled))))

procedure(wxOjMicron(value scale)
  if(listp(value)
    then foreach(mapcar entry value wxOjMicron(entry scale))
    else
      unless(integerp(value) error("JSON: expected integer DBU, received %L\n" value))
      value/(1.0*scale)))

procedure(wxOjTyped(rows field)
  let((items)
    items = wxOjObj()
    foreach(row rows
      wxOjMapPut(items car(row) wxOjFields(list("type" field) cdr(row))))
    items))

procedure(wxOjCollectTech(profile row)
  let((key entry)
    case(car(row)
      ("tech"
        profile["format"] = "oa-tech/1"
        profile["technology"] = cadr(row)
        profile["dbuPerMicron"] = fix(caddr(row))
        profile["grid"] = cadddr(row)
        foreach(group '("layers" "devices" "vias") profile[group] = wxOjObj()))
      ("layer"
        key = wxOjLayerId(cadr(row))
        profile["layers"][key] = wxOjFields('("layerNumber" "purposeNumber") cddr(row)))
      ("viaDef"
        profile["vias"][cadr(row)] = wxOjFields(
          '("lowerLayer" "lowerNumber" "upperLayer" "upperNumber" "nativeParams"
            "implant1" "implant2" "wellOrSubstrate" "type" "master") cddr(row)))
      ("device"
        key = wxOjMasterId(cadr(row) profile["technology"])
        entry = wxOjObj()
        entry["version"] = caddr(row)
        entry["parameters"] = wxOjTyped(cadddr(row) "default")
        entry["terminals"] = wxOjArray(sort(nth(4 row) 'alphalessp))
        entry["bbox"] = nth(5 row)
        profile["devices"][key] = entry)
      ("unavailable"
        wxOjDict(profile "unavailable")[wxOjMasterId(cadr(row) profile["technology"])] = caddr(row)))))

procedure(wxOjNewState()
  let((state)
    state = wxOjObj()
    state["profile"] = wxOjObj()
    state["cells"] = wxOjObj()
    state["evidence"] = wxOjObj()
    state))

procedure(wxOjDeviceSummary(device)
  wxOjFields('("terminals" "version" "nativeSha256")
    list(device["terminals"] device["version"] wxOjSha256(wxOjText(device)))))

procedure(wxOjCheckProfile(profile catalog)
  let((key expected saved)
    unless(member(catalog["format"] '("oa-tech/1" "oa-tech/2"))
      error("JSON: unsupported technology format\n"))
    foreach(field '("technology" "dbuPerMicron" "grid")
      unless(equal(profile[field] catalog[field]) error("JSON: mismatch %s\n" field)))
    foreach(group '("layers" "vias" "devices")
      foreach(key wxOjKeys(profile[group])
        saved = catalog[group][key]
        unless(saved error("JSON: no %s/%s in technology file\n" group key))
        expected = profile[group][key]
        when(group == "devices"
          when(catalog["unavailable"] && catalog["unavailable"][key]
            error("JSON: unavailable device %s\n" key))
          when(catalog["format"] == "oa-tech/2"
            expected = wxOjDeviceSummary(expected)))
        unless(wxOjText(expected) == wxOjText(saved)
          error("JSON: technology mismatch for %s/%s\n" group key))))
    t))

procedure(wxOjAllowed(obj fields context)
  unless(tablep(obj) error("JSON: expected object for %L\n" context))
  foreach(field obj->?
    unless(member(field fields) error("JSON: unexpected field %s in %L\n" field context)))
  t)

procedure(wxOjTake(obj keys)
  foreach(mapcar key keys
    unless(member(key obj->?) error("JSON: missing field %s\n" key))
    obj[key]))

procedure(wxOjShapeKeys(kind)
  case(kind
    (("rect" "ellipse") '("bbox"))
    ("arc" '("ellipseBBox" "bbox"))
    ("donut" '("center" "outerRadius" "innerRadius"))
    (("line" "polygon") '("points"))
    ("path" '("width" "points" "pathStyle"))
    ("pathSeg" '("width" "points" "endStyles"))
    ("label" '("origin" "text" "justify" "orientation" "font" "height"))
    (t error("JSON: unknown figure type %L\n" kind))))

procedure(wxOjRodFields()
  '("type" "name" "layer" "net" "choppable" "beginOffset" "endOffset" "enclosure"
    "width" "separation" "justification" "length" "space" "gap" "beginSegOffset"
    "endSegOffset" "diagonal"))

procedure(wxOjDisplayFields()
  '("layer" "ownerType" "owner" "attribute" "origin" "justify" "orientation"
    "font" "height" "drafted" "overbar" "visible" "nameVisible" "valueVisible"))

procedure(wxOjMarkFields()
  '("points" "message" "tool" "visible" "closed" "severity" "shortMessage" "deleteWhen"))

procedure(wxOjAttach(obj membership)
  when(membership
    obj["group"] = car(membership)
    when(cadr(membership) obj["groupIndex"] = cadr(membership)))
  obj)

procedure(wxOjShape(pair net geometry scale)
  let((kind data keys obj)
    kind = case(car(geometry) ("poly" "polygon") ("seg" "pathSeg") (t car(geometry)))
    keys = wxOjShapeKeys(kind)
    data = cdr(geometry)
    case(kind
      (("rect" "ellipse" "arc")
        data = foreach(mapcar box data wxOjDbu(append(car(box) cadr(box)) scale)))
      (("polygon" "line" "donut") data = wxOjDbu(data scale))
      (("path" "pathSeg")
        when(cadddr(data) keys = append(keys '("extensions")))
        data = append(list(wxOjDbu(car(data) scale) wxOjDbu(cadr(data) scale) caddr(data))
          when(cadddr(data) list(wxOjDbu(cadddr(data) scale)))))
      ("label"
        data = list(wxOjDbu(car(data) scale) cadr(data) caddr(data) cadddr(data)
          nth(4 data) wxOjDbu(nth(5 data) scale))))
    obj = wxOjFields(keys data)
    obj["type"] = kind
    obj["layer"] = wxOjLayerId(pair)
    when(net obj["net"] = net)
    obj))

procedure(wxOjPart(part scale)
  let((obj)
    obj = wxOjObj()
    foreach((key value) wxOjRodFields() part
      when(value
        obj[key] = cond(
          (key == "layer" wxOjLayerId(value))
          (numberp(value) wxOjDbu(value scale))
          (t value))))
    obj["choppable"] = wxOjBool(nth(4 part))
    obj))

procedure(wxOjInstFromOA(state row)
  let((obj profile device params edits ref terms array scale links)
    profile = state["profile"]
    scale = profile["dbuPerMicron"]
    obj = wxOjObj()
    ref = if(nth(9 row)
      then strcat("pdk:" wxOjMasterId(caddr(row) profile["technology"]))
      else wxOjMasterId(caddr(row) state["library"]))
    obj["master"] = ref
    obj["origin"] = wxOjDbu(cadddr(row) scale)
    unless(nth(4 row) == "R0" obj["orientation"] = nth(4 row))
    array = nth(5 row)
    when(array
      obj["array"] = wxOjFields('("rows" "columns" "rowPitch" "columnPitch")
        append(list(car(array) cadr(array)) wxOjDbu(cddr(array) scale))))
    when(nth(6 row)
      links = wxOjObj()
      foreach(pair nth(6 row) wxOjMapPut(links car(pair) cadr(pair)))
      obj["terminalNets"] = links)
    when(nth(8 row) obj["physicalOnly"] = t)
    when(nth(9 row)
      device = profile["devices"][substring(ref 5)]
      unless(device error("JSON: no signature for %s\n" ref))
      params = device["parameters"]
      unless(length(params) == length(nth(7 row)) error("JSON: parameter set changed %s\n" ref))
      edits = wxOjObj()
      foreach(param nth(7 row)
        unless(params[car(param)] && params[car(param)]["type"] == cadr(param)
          error("JSON: native parameter mismatch %s/%s\n" ref car(param)))
        unless(equal(params[car(param)]["default"] caddr(param))
          edits[car(param)] = caddr(param)))
      when(edits->? obj["parameters"] = edits)
      terms = wxOjArray(sort(nth(10 row) 'alphalessp))
      unless(equal(terms device["terminals"]) obj["evaluatedTerminals"] = terms))
    wxOjAttach(obj nth(12 row))))

procedure(wxOjCollect(state row)
  let((tag profile ref cell scale key obj parts pin params)
    tag = car(row)
    profile = state["profile"]
    ref = state["ref"]
    when(ref cell = state["cells"][ref])
    scale = profile["dbuPerMicron"]
    key = cadr(row)
    case(tag
      (("tech" "layer" "viaDef" "device" "unavailable") wxOjCollectTech(profile row))
      ("cell"
        unless(state["library"] state["library"] = car(key))
        ref = wxOjMasterId(key state["library"])
        unless(state["top"] state["top"] = ref)
        state["ref"] = ref
        wxOjMapPut(state["cells"] ref wxOjObj())
        state["evidence"][ref] = list(list("bbox" caddr(row))))
      ("resume" state["ref"] = wxOjMasterId(key state["library"]))
      ("net" wxOjMapPut(wxOjDict(cell "nets") key caddr(row)))
      ("term"
        wxOjMapPut(wxOjDict(cell "terminals") key wxOjFields('("net" "direction") cddr(row))))
      ("properties" when(key cell["properties"] = wxOjTyped(key "value")))
      ("fig"
        obj = wxOjShape(key caddr(row) cadddr(row) scale)
        pin = nth(4 row)
        when(pin obj["terminal"] = car(pin) obj["pin"] = cadr(pin))
        cell["shapes"] = cons(wxOjAttach(obj nth(5 row)) cell["shapes"]))
      ("rod"
        obj = wxOjObj()
        obj["master"] = wxOjShape(caddr(row) cadddr(row) nth(4 row) scale)
        when(obj["master"]["type"] == "path" obj["choppable"] = wxOjBool(nth(6 row)))
        when(nth(7 row) obj["chopHoles"] = nth(7 row))
        when(nth(8 row) obj["sharedProperties"] = wxOjTyped(nth(8 row) "value"))
        parts = foreach(mapcar part nth(5 row) wxOjPart(part scale))
        when(parts
          obj["subparts"] = sort(parts lambda((left right)
            atoi(substring(left["name"] 8)) < atoi(substring(right["name"] 8)))))
        wxOjMapPut(wxOjDict(cell "rods") key obj))
      ("rodProof"
        state["evidence"][ref] = cons(row state["evidence"][ref]))
      ("group"
        obj = wxOjFields('("origin" "orientation" "ordered")
          list(wxOjDbu(caddr(row) scale) cadddr(row) wxOjBool(nth(4 row))))
        wxOjMapPut(wxOjDict(cell "figureGroups") key obj))
      ("marker"
        obj = wxOjFields(wxOjMarkFields() cdr(row))
        obj["points"] = wxOjDbu(key scale)
        obj["visible"] = wxOjBool(obj["visible"])
        obj["closed"] = wxOjBool(obj["closed"])
        cell["markers"] = cons(obj cell["markers"]))
      ("boundary"
        obj = wxOjFields('("type" "points" "edgeNames" "name") cdr(row))
        obj["points"] = wxOjDbu(obj["points"] scale)
        cell["boundaries"] = cons(obj cell["boundaries"]))
      ("blockage"
        obj = wxOjFields('("type" "points" "layer") list(key wxOjDbu(caddr(row) scale) cadddr(row)))
        cell["blockages"] = cons(obj cell["blockages"]))
      ("display"
        obj = wxOjFields(wxOjDisplayFields() cdr(row))
        obj["layer"] = wxOjLayerId(key)
        foreach(field '("origin" "height") obj[field] = wxOjDbu(obj[field] scale))
        foreach(field '("drafted" "overbar" "visible" "nameVisible" "valueVisible")
          obj[field] = wxOjBool(obj[field]))
        cell["textDisplays"] = cons(obj cell["textDisplays"]))
      ("via"
        obj = wxOjFields('("viaDef" "origin") list(key wxOjDbu(caddr(row) scale)))
        unless(cadddr(row) == "R0" obj["orientation"] = cadddr(row))
        when(nth(4 row) obj["net"] = nth(4 row))
        when(nth(5 row)
          params = wxOjDict(obj "parameters")
          foreach(pair nth(5 row) wxOjMapPut(params car(pair) cadr(pair))))
        cell["vias"] = cons(wxOjAttach(obj nth(8 row)) cell["vias"])
        state["evidence"][ref] = cons(list("via" key caddr(row) nth(7 row)) state["evidence"][ref]))
      ("inst"
        obj = wxOjInstFromOA(state row)
        wxOjMapPut(wxOjDict(cell "instances") key obj)
        state["evidence"][ref] = cons(list("inst" key nth(11 row)) state["evidence"][ref]))
      ("omitted" error("JSON: %d unsupported text displays in %s\n" key ref))
      ("end" state["complete"] = t)
      (("native" "leaf" "child") nil)
      (t error("JSON: unsupported export record %L\n" tag)))))

procedure(wxOjSortRecords(records)
  let((pairs)
    pairs = foreach(mapcar obj records list(wxOjText(obj) obj))
    foreach(mapcar pair sort(pairs lambda((left right) alphalessp(car(left) car(right)))) cadr(pair))))

procedure(wxOjNormalize(doc)
  let((cell)
    foreach(ref wxOjKeys(doc["cells"])
      cell = doc["cells"][ref]
      foreach(field '("shapes" "vias" "boundaries" "blockages" "textDisplays" "markers")
        when(cell[field]
          cell[field] = wxOjArray(wxOjSortRecords(wxOjItems(cell[field]))))))
    doc))

procedure(wxOjCollectLayout(key libraries)
  let((state profile doc)
    state = wxOjNewState()
    wxOjExport(key libraries state)
    profile = state["profile"]
    unless(state["complete"] && state["top"] error("JSON: incomplete OA capture\n"))
    doc = wxOjFields('("format" "library" "top" "technology" "dbuPerMicron" "technologySha256" "cells")
      list("oa-layout/1" state["library"] state["top"] profile["technology"] profile["dbuPerMicron"]
        wxOjSha256(wxOjText(profile)) state["cells"]))
    state["document"] = wxOjNormalize(doc)
    state))

procedure(wxOjCapture(key catalog)
  let((state)
    state = wxOjCollectLayout(key wxOjItems(catalog["deviceLibraries"]))
    wxOjCheckProfile(state["profile"] catalog)
    state))

procedure(wxOjTechFile(techDir techName)
  unless(wxOjSafeName(techName) && !index(techName "/") && !index(techName "\\") &&
      !member(techName '("." ".."))
    error("JSON: unsafe technology name\n"))
  if(pcreMatchp("[.]json$" techDir) techDir strcat(techDir "/" techName ".json")))

procedure(wxOjTechRead(techDir techName)
  let((file catalog)
    file = wxOjTechFile(techDir techName)
    unless(isFile(file) error("JSON: missing process file %s\n" file))
    catalog = wxOjParse(infile(file))
    unless(catalog["technology"] == techName && member(catalog["format"] '("oa-tech/1" "oa-tech/2"))
      error("JSON: wrong process file %s\n" file))
    catalog))

procedure(wxOjTechName(library)
  let((lib tech)
    lib = ddGetObj(wxOjSafeName(library))
    unless(lib error("JSON: unknown library %L\n" library))
    tech = techGetTechFile(lib)~>libName
    unless(tech error("JSON: no technology attached to %s\n" library))
    tech))

procedure(wxOjCatalogLibraries(techName libraries)
  let((result)
    result = list(techName)
    foreach(lib libraries
      unless(member(lib result)
        unless(wxOjTechName(lib) == techName
          error("JSON: PDK library %s is not attached to %s\n" lib techName))
        result = cons(lib result)))
    sort(result 'alphalessp)))

procedure(wxOjCatalogData(library deviceLibraries)
  let((state profile device)
    state = wxOjNewState()
    wxOjCatalog(library deviceLibraries state)
    unless(state["complete"] error("JSON: incomplete PDK export\n"))
    profile = state["profile"]
    foreach(alias wxOjKeys(profile["devices"])
      device = profile["devices"][alias]
      profile["devices"][alias] = wxOjDeviceSummary(device))
    profile["format"] = "oa-tech/2"
    profile["deviceLibraries"] = deviceLibraries
    profile))

procedure(wxOjDirectory(path write)
  let((parent)
    unless(isDir(path)
      when(isFile(path) error("JSON: not a directory: %s\n" path))
      parent = wxOjParent(path)
      when(parent == path error("JSON: cannot resolve directory: %s\n" path))
      wxOjDirectory(parent write)
      when(write
        unless(createDir(path) || isDir(path)
          error("JSON: cannot create directory: %s\n" path))))
    when(isDir(path) && !isWritable(path)
      error("JSON: directory is not writable: %s\n" path))
    path))

procedure(wxOjNewFile(file)
  let((path)
    path = simplifyFilename(wxOjSafeName(file))
    unless(pcreMatchp("[.]json$" path) && !isFile(path) && !isDir(path)
      error("JSON: expected a new .json file: %s\n" path))
    wxOjDirectory(wxOjParent(path) nil)
    path))

procedure(wxOjSaveCatalog(file profile)
  let((unavailable)
    unavailable = wxOjKeys(profile["unavailable"])
    wxOjDirectory(wxOjParent(file) t)
    wxOjSave(file profile)
    printf("JSON: %d layers, %d devices, %d vias, unavailable: %L\n"
      length(profile["layers"]) length(profile["devices"]) length(profile["vias"])
      unavailable)
    when(unavailable
      warn("JSON: %d unavailable masters in %s. Review the unavailable section.\n"
        length(unavailable) file))
    file))

procedure(wxJsonCatalog(library deviceLibraries techDir)
  let((tech file libraries)
    tech = wxOjTechName(library)
    file = wxOjNewFile(wxOjTechFile(wxOjSafeName(techDir) tech))
    libraries = wxOjCatalogLibraries(tech deviceLibraries)
    wxOjSaveCatalog(file wxOjCatalogData(library libraries))))

procedure(wxJsonGenerateTech(library)
  let((cv)
    unless(library
      cv = wxOjActiveLayout()
      unless(cv error("JSON: focus a layout or specify a library name\n"))
      library = cv~>libName)
    wxJsonCatalog(library nil wxOjUiTechDir)))

procedure(wxOjNextLayoutFile(key directory)
  let((stem file serial)
    wxOjMasterId(key car(key))
    stem = strcat(simplifyFilename(wxOjSafeName(directory)) "/" buildString(key "_"))
    file = strcat(stem ".json")
    serial = 1
    while(isFile(file) || isDir(file)
      serial = serial + 1
      file = sprintf(nil "%s_%d.json" stem serial))
    file))

procedure(wxOjGenerate(key file techDir extra write)
  let((tech process newProcess libraries catalog state used summary)
    wxOjMasterId(key car(key))
    tech = wxOjTechName(car(key))
    file = wxOjNewFile(file)
    process = simplifyFilename(wxOjTechFile(wxOjSafeName(techDir) tech))
    when(process == file error("JSON: layout and process files must be distinct\n"))
    newProcess = !isFile(process)
    if(newProcess
      then
        wxOjNewFile(process)
        when(strncmp(file strcat(process "/") strlen(process)+1) == 0 ||
            strncmp(process strcat(file "/") strlen(file)+1) == 0
          error("JSON: output files cannot also be parent directories\n"))
        libraries = wxOjCatalogLibraries(tech extra)
      else
        catalog = wxOjTechRead(process tech)
        libraries = wxOjItems(catalog["deviceLibraries"])
        foreach(lib extra
          unless(member(lib libraries)
            error("JSON: %s not in %s. Generate a fresh process file including this library.\n"
              lib process))))
    when(member(car(key) libraries) || car(key) == tech
      error("JSON: design library cannot be a PDK library: %s\n" car(key)))
    state = wxOjCollectLayout(key libraries)
    used = state["profile"]
    when(newProcess
      catalog = wxOjCatalogData(car(key) libraries)
      foreach(group '("layers" "vias" "devices")
        foreach(alias wxOjKeys(used[group])
          unless(catalog[group][alias]
            catalog[group][alias] = if(group == "devices"
              wxOjDeviceSummary(used[group][alias]) used[group][alias])))))
    wxOjCheckProfile(used catalog)
    when(write
      when(newProcess wxOjSaveCatalog(process catalog))
      wxOjDirectory(wxOjParent(file) t)
      wxOjSave(file state["document"]))
    summary = sprintf(nil "%s %d cells | %s: %s | %s"
      if(write "Exported" "Checked") length(state["cells"]) tech
      if(newProcess if(write "created process" "will create process") "verified process") file)
    when(catalog["unavailable"]
      summary = strcat(summary sprintf(nil "\nUnavailable masters: %d (not used by this design)"
        length(catalog["unavailable"]))))
    unless(write summary = strcat(summary "\nNo files written."))
    list(file process summary)))

procedure(wxJsonExport(library cell view file techDir)
  let((result)
    result = wxOjGenerate(list(library cell view) file techDir nil t)
    printf("JSON: %s\n" caddr(result))
    car(result)))

procedure(wxJsonGenerateFor(library cell view root extraLibraries)
  let((key result)
    key = list(library cell view)
    root = simplifyFilename(wxOjSafeName(root))
    result = wxOjGenerate(key wxOjNextLayoutFile(key strcat(root "/output"))
      strcat(root "/processes") extraLibraries t)
    printf("JSON: %s\n" caddr(result))
    list(car(result) cadr(result))))

procedure(wxJsonGenerate()
  let((cv)
    cv = wxOjActiveLayout()
    unless(cv error("JSON: focus one layout or use wxJsonGenerateFor.\n"))
    wxJsonGenerateFor(cv~>libName cv~>cellName cv~>viewName wxOjUiRoot nil)))

procedure(wxOjAlias(ref)
  when(strncmp(wxOjSafeName(ref) "pdk:" 4) == 0
    wxOjSafeName(substring(ref 5))))

procedure(wxOjUseLayer(layers item)
  when(item["layer"] layers[item["layer"]] = t))

procedure(wxOjContract(doc library catalog)
  let((layers devices vias cell alias state profile)
    wxOjAllowed(doc '("format" "library" "top" "technology" "dbuPerMicron" "technologySha256" "cells") "layout")
    unless(doc["format"] == "oa-layout/1" && doc["technology"] == catalog["technology"] &&
        techGetTechFile(ddGetObj(library))~>libName == doc["technology"] &&
        integerp(doc["dbuPerMicron"]) && doc["dbuPerMicron"] == catalog["dbuPerMicron"] &&
        doc["dbuPerMicron"] > 0 && !member(library wxOjItems(catalog["deviceLibraries"])) &&
        library != doc["technology"]
      error("JSON: incompatible target technology, library or units\n"))
    layers = wxOjObj() devices = wxOjObj() vias = wxOjObj()
    foreach(ref wxOjKeys(doc["cells"])
      cell = doc["cells"][ref]
      foreach(field '("shapes" "textDisplays" "blockages")
        foreach(item wxOjItems(cell[field]) wxOjUseLayer(layers item)))
      foreach(key wxOjKeys(cell["rods"])
        wxOjUseLayer(layers cell["rods"][key]["master"])
        foreach(part wxOjItems(cell["rods"][key]["subparts"]) wxOjUseLayer(layers part)))
      foreach(item wxOjItems(cell["vias"]) vias[wxOjSafeName(item["viaDef"])] = t)
      foreach(inst wxOjKeys(cell["instances"])
        alias = wxOjAlias(cell["instances"][inst]["master"])
        when(alias
          unless(catalog["devices"][alias] && !(catalog["unavailable"] && catalog["unavailable"][alias])
            error("JSON: device unavailable %s\n" alias))
          devices[alias] = wxOjMasterKey(alias doc["technology"])
          when(car(devices[alias]) == library error("JSON: target is a device library\n")))))
    state = wxOjNewState()
    wxOjDescribe(library foreach(mapcar layer wxOjKeys(layers) wxOjLayerPair(layer))
      wxOjKeys(vias) foreach(mapcar key wxOjKeys(devices) devices[key]) state)
    profile = state["profile"]
    wxOjCheckProfile(profile catalog)
    profile))

procedure(wxOjVisit(doc ref state depth)
  let((cell child)
    unless(depth <= 256 error("JSON: excessive hierarchy\n"))
    wxOjMasterKey(ref doc["library"])
    cell = doc["cells"][ref]
    unless(cell error("JSON: missing child %s\n" ref))
    when(state["active"][ref] error("JSON: recursive master %s\n" ref))
    unless(state["done"][ref]
      state["active"][ref] = t
      foreach(inst wxOjKeys(cell["instances"])
        child = cell["instances"][inst]["master"]
        unless(wxOjAlias(child) wxOjVisit(doc child state depth+1)))
      state["active"][ref] = nil
      state["done"][ref] = t
      state["order"] = cons(ref state["order"]))))

procedure(wxOjOrder(doc)
  let((state)
    state = wxOjFields('("active" "done") list(wxOjObj() wxOjObj()))
    wxOjVisit(doc doc["top"] state 0)
    unless(length(state["order"]) == length(doc["cells"])
      error("JSON: unreachable design cells\n"))
    reverse(state["order"])))

procedure(wxOjTargets(doc library prefix)
  let((counts targets keys key target id cellName)
    counts = makeTable("wxOjCounts" 0)
    targets = wxOjObj() keys = wxOjObj()
    foreach(ref wxOjKeys(doc["cells"])
      key = wxOjMasterKey(ref doc["library"])
      counts[cdr(key)] = counts[cdr(key)] + 1)
    foreach(ref wxOjKeys(doc["cells"])
      key = wxOjMasterKey(ref doc["library"])
      cellName = cadr(key)
      when(counts[cdr(key)] > 1 && ref != doc["top"] && car(key) != doc["library"]
        cellName = strcat(car(key) "__" cellName))
      target = list(library strcat(prefix cellName) caddr(key))
      id = wxOjMasterId(target library)
      wxOjMapPut(keys id t)
      targets[ref] = target)
    targets))

procedure(wxOjPoint(point)
  listp(point) && length(point) == 2 && forall(coord point integerp(coord)))

procedure(wxOjPoints(points minimum)
  listp(points) && length(points) >= minimum && forall(point points wxOjPoint(point)))

procedure(wxOjOrient(orient)
  unless(member(orient '("R0" "R90" "R180" "R270" "MX" "MY" "MXR90" "MYR90"))
    error("JSON: invalid orientation %L\n" orient))
  orient)

procedure(wxOjBound(cell net)
  when(net
    unless(cell["nets"] && cell["nets"][wxOjSafeName(net)] error("JSON: unknown net %L\n" net)))
  net)

procedure(wxOjDrawing(obj cell scale)
  let((kind keys data pin layer width points variable ends)
    kind = obj["type"]
    keys = wxOjShapeKeys(kind)
    wxOjAllowed(obj append(keys '("layer" "type" "net" "pin" "terminal" "group" "groupIndex" "extensions")) kind)
    layer = wxOjLayerPair(obj["layer"])
    when(obj["terminal"] || member("pin" obj->?)
      unless(obj["net"] && cell["terminals"] && cell["terminals"][obj["terminal"]] &&
          cell["terminals"][obj["terminal"]]["net"] == obj["net"] && member("pin" obj->?)
        error("JSON: bad pin %L\n" obj["pin"]))
      pin = list(obj["terminal"] obj["pin"]))
    data = wxOjTake(obj keys)
    points = obj["points"]
    case(kind
      (("rect" "ellipse" "arc")
        data = foreach(mapcar box data
          unless(length(box) == 4 && car(box) < caddr(box) && cadr(box) < cadddr(box)
            error("JSON: invalid bbox %L\n" box))
          wxOjMicron(list(list(car(box) cadr(box)) cddr(box)) scale)))
      ("donut"
        unless(wxOjPoint(car(data)) && cadr(data) > caddr(data) && caddr(data) > 0
          error("JSON: invalid donut\n"))
        data = wxOjMicron(data scale))
      (("polygon" "line")
        unless(wxOjPoints(points if(kind == "line" 2 3)) error("JSON: invalid points\n"))
        when(kind == "polygon" kind = "poly")
        data = wxOjMicron(data scale))
      (("path" "pathSeg")
        width = car(data) ends = caddr(data)
        unless(integerp(width) && width > 0 && wxOjPoints(points 2)
          error("JSON: invalid path\n"))
        if(kind == "pathSeg"
          then
            unless(length(points) == 2 && length(ends) == 2 &&
                forall(style ends member(style '("truncate" "extend" "variable" "chamfer")))
              error("JSON: invalid pathSeg\n"))
            kind = "seg" variable = member("variable" ends)
          else
            unless(member(ends '("truncateExtend" "extendExtend" "roundRound" "varExtendExtend"))
              error("JSON: invalid pathStyle\n"))
            variable = ends == "varExtendExtend")
        data = list(wxOjMicron(width scale) wxOjMicron(points scale) ends)
        when(variable
          unless(wxOjPoint(obj["extensions"]) error("JSON: missing end extensions\n"))
          data = append(data list(wxOjMicron(obj["extensions"] scale)))))
      ("label"
        unless(wxOjPoint(car(data)) && stringp(cadr(data)) && wxOjOrient(obj["orientation"])
            && obj["height"] > 0 error("JSON: invalid label\n"))
        data = list(wxOjMicron(car(data) scale) cadr(data) caddr(data) cadddr(data)
          nth(4 data) wxOjMicron(nth(5 data) scale))))
    when(obj["extensions"] && !variable error("JSON: unexpected extensions\n"))
    list(layer wxOjBound(cell obj["net"]) cons(kind data) pin)))

procedure(wxOjParamValue(kind value)
  unless(case(kind
      ("string" stringp(value))
      ("float" numberp(value))
      ("int" integerp(value))
      ("boolean" member(value '(nil t wxOjFalse "TRUE" "FALSE" "true" "false" "t" "nil")))
      ("ILList" listp(wxOjItems(value))))
    error("JSON: bad value for native type %L\n" kind))
  if(kind == "float" value*1.0 wxOjRaw(value)))

procedure(wxOjPropRows(props)
  foreach(mapcar key wxOjKeys(props)
    let((prop)
      prop = props[key]
      wxOjAllowed(prop '("type" "value") key)
      unless(member(prop["type"] '("string" "float" "int")) && !member(key '("instance#" "lxStickyNet"))
        error("JSON: unsupported property %L\n" key))
      list(key prop["type"] wxOjParamValue(prop["type"] prop["value"])))))

procedure(wxOjRodRecord(key obj cell scale)
  let((drawing parts holes fields indexNum)
    wxOjAllowed(obj '("master" "choppable" "subparts" "chopHoles" "sharedProperties") key)
    drawing = wxOjDrawing(obj["master"] cell scale)
    unless(member(car(caddr(drawing)) '("rect" "path" "poly")) && !cadddr(drawing)
      error("JSON: invalid ROD master %L\n" key))
    fields = wxOjRodFields()
    indexNum = 0
    parts = foreach(mapcar part wxOjItems(obj["subparts"])
      wxOjAllowed(part fields key)
      unless(part["name"] == sprintf(nil "subpart%d" indexNum) &&
          member(part["type"] '("enclosurePath" "offsetPath" "rectangle")) &&
          member(part["choppable"] '(t wxOjFalse)) && !(obj["choppable"] == t && part["choppable"] != t)
        error("JSON: invalid subpart in %s\n" key))
      indexNum = indexNum + 1
      wxOjBound(cell part["net"])
      foreach(mapcar field fields
        cond(
          (field == "layer" wxOjLayerPair(part[field]))
          (numberp(part[field]) wxOjMicron(part[field] scale))
          (t wxOjRaw(part[field])))))
    holes = wxOjItems(obj["chopHoles"])
    when(holes && !(parts && obj["choppable"] == 'wxOjFalse && forall(hole holes wxOjPoints(hole 2)))
      error("JSON: unsupported chop holes\n"))
    list("rod" key drawing parts wxOjRaw(obj["choppable"]) wxOjMicron(holes scale)
      wxOjPropRows(obj["sharedProperties"]))))

procedure(wxOjInstRecord(inst obj doc cell profile targets id)
  let((ref alias master device defaults ports params array links scale childNets termName parentNet localNet)
    wxOjAllowed(obj '("master" "origin" "orientation" "terminalNets" "parameters"
      "evaluatedTerminals" "array" "physicalOnly" "group" "groupIndex") inst)
    ref = obj["master"]
    alias = wxOjAlias(ref)
    scale = profile["dbuPerMicron"]
    unless(wxOjPoint(obj["origin"]) error("JSON: missing origin %s\n" inst))
    if(alias
      then
        master = wxOjMasterKey(alias profile["technology"])
        device = profile["devices"][alias]
        defaults = device["parameters"]
        ports = wxOjItems(if(obj["evaluatedTerminals"] obj["evaluatedTerminals"] device["terminals"]))
        params = foreach(mapcar key wxOjKeys(obj["parameters"])
          unless(defaults[key] error("JSON: %s/%s unknown parameter\n" inst key))
          list(key defaults[key]["type"] wxOjParamValue(defaults[key]["type"] obj["parameters"][key])))
      else
        master = targets[ref]
        unless(master && !obj["parameters"] && !obj["evaluatedTerminals"]
          error("JSON: invalid ordinary child %L\n" ref))
        ports = wxOjKeys(doc["cells"][ref]["terminals"]))
    childNets = wxOjObj()
    links = foreach(mapcar termName wxOjKeys(obj["terminalNets"])
      unless(member(termName ports) error("JSON: missing terminal %s/%s\n" inst termName))
      parentNet = wxOjBound(cell obj["terminalNets"][termName])
      when(!alias && parentNet
        localNet = doc["cells"][ref]["terminals"][termName]["net"]
        when(childNets[localNet] && childNets[localNet] != parentNet
          error("JSON: conflicting parent nets on %s/%s\n" inst localNet))
        childNets[localNet] = parentNet)
      list(termName parentNet))
    when(obj["array"]
      array = wxOjTake(obj["array"] '("rows" "columns" "rowPitch" "columnPitch"))
      unless(!links && !obj["physicalOnly"] && forall(num array integerp(num)) &&
          car(array) > 0 && cadr(array) > 0 && (car(array) == 1 || caddr(array) != 0) &&
          (cadr(array) == 1 || cadddr(array) != 0)
        error("JSON: unsupported mosaic %s\n" inst))
      array = list(car(array) cadr(array) wxOjMicron(caddr(array) scale) wxOjMicron(cadddr(array) scale)))
    list("inst" wxOjSafeName(inst) master wxOjMicron(obj["origin"] scale)
      wxOjOrient(obj["orientation"] || "R0") array params wxOjRaw(obj["physicalOnly"]) links
      sort(copy(ports) 'alphalessp) if(alias t nil) id)))

procedure(wxOjMember(groups cell obj id)
  let((key defn)
    key = obj["group"]
    when(key || member("groupIndex" obj->?)
      unless(key && cell["figureGroups"] && cell["figureGroups"][key]
        error("JSON: unknown figure group %L\n" key))
      defn = cell["figureGroups"][key]
      unless(if(defn["ordered"] == t integerp(obj["groupIndex"]) !obj["groupIndex"])
        error("JSON: bad group index %L\n" key))
      groups[key] = cons(list(obj["groupIndex"] id) groups[key]))))

procedure(wxOjCellPlan(doc ref profile targets)
  let((cell rows scale obj net data groups members keys indexNum id params owners)
    cell = doc["cells"][ref]
    wxOjAllowed(cell '("nets" "terminals" "properties" "shapes" "vias" "instances" "boundaries"
                      "blockages" "textDisplays" "markers" "figureGroups" "rods") ref)
    scale = profile["dbuPerMicron"]
    groups = wxOjObj()
    when(cell["properties"]
      rows = cons(list("properties" wxOjPropRows(cell["properties"])) rows))
    foreach(key wxOjKeys(cell["nets"])
      rows = cons(list("net" wxOjSafeName(key) wxOjSafeName(cell["nets"][key])) rows))
    foreach(key wxOjKeys(cell["terminals"])
      obj = cell["terminals"][key]
      wxOjAllowed(obj '("net" "direction") key)
      net = wxOjBound(cell wxOjSafeName(obj["net"]))
      rows = cons(list("term" wxOjSafeName(key) net wxOjSafeName(obj["direction"])) rows))
    foreach(key wxOjKeys(cell["rods"])
      rows = cons(wxOjRodRecord(wxOjSafeName(key) cell["rods"][key] cell scale) rows))
    foreach(item wxOjItems(cell["boundaries"])
      wxOjAllowed(item '("type" "points" "edgeNames" "name") ref)
      unless(member(item["type"] '("PRBoundary" "snapBoundary" "areaBoundary")) &&
          wxOjPoints(item["points"] 3) && length(item["points"]) == length(item["edgeNames"])
        error("JSON: invalid boundary in %s\n" ref))
      rows = cons(list("boundary" item["type"] wxOjMicron(item["points"] scale)
        item["edgeNames"] item["name"]) rows))
    foreach(item wxOjItems(cell["blockages"])
      wxOjAllowed(item '("type" "points" "layer") ref)
      unless(wxOjPoints(item["points"] 3) && (item["layer"] || item["type"] == "placement")
        error("JSON: invalid blockage in %s\n" ref))
      rows = cons(list("blockage" item["type"] wxOjMicron(item["points"] scale) item["layer"]) rows))
    foreach(item wxOjItems(cell["markers"])
      wxOjAllowed(item wxOjMarkFields() ref)
      data = wxOjRaw(wxOjTake(item wxOjMarkFields()))
      rows = cons(cons("marker" cons(wxOjMicron(car(data) scale) cdr(data))) rows))
    indexNum = 0
    foreach(item wxOjItems(cell["shapes"])
      id = sprintf(nil "fig%d" indexNum)
      wxOjMember(groups cell item id)
      rows = cons(cons("fig" append(wxOjDrawing(item cell scale) list(id))) rows)
      indexNum = indexNum + 1)
    indexNum = 0
    foreach(item wxOjItems(cell["vias"])
      wxOjAllowed(item '("viaDef" "origin" "orientation" "net" "parameters" "group" "groupIndex") ref)
      id = sprintf(nil "via%d" indexNum)
      wxOjMember(groups cell item id)
      unless(wxOjPoint(item["origin"]) && profile["vias"][item["viaDef"]]
        error("JSON: bad via in %s\n" ref))
      params = foreach(mapcar key wxOjKeys(item["parameters"])
        list(wxOjSafeName(key) wxOjRaw(item["parameters"][key])))
      rows = cons(list("via" item["viaDef"] wxOjMicron(item["origin"] scale)
        wxOjOrient(item["orientation"] || "R0") wxOjBound(cell item["net"]) params id) rows)
      indexNum = indexNum + 1)
    indexNum = 0
    foreach(inst wxOjKeys(cell["instances"])
      id = sprintf(nil "inst%d" indexNum)
      obj = cell["instances"][inst]
      wxOjMember(groups cell obj id)
      rows = cons(wxOjInstRecord(inst obj doc cell profile targets id) rows)
      indexNum = indexNum + 1)
    foreach(key wxOjKeys(cell["figureGroups"])
      obj = cell["figureGroups"][key]
      wxOjAllowed(obj '("ordered" "origin" "orientation") key)
      members = groups[key]
      unless(members && wxOjPoint(obj["origin"]) && member(obj["ordered"] '(t wxOjFalse))
        error("JSON: bad group %s\n" key))
      when(obj["ordered"] == t
        members = sort(members lambda((left right) car(left) < car(right)))
        indexNum = 0
        foreach(entry members
          unless(car(entry) == indexNum error("JSON: group order in %s\n" key))
          indexNum = indexNum + 1))
      rows = cons(list("group" key wxOjMicron(obj["origin"] scale) wxOjOrient(obj["orientation"])
        wxOjRaw(obj["ordered"]) foreach(mapcar entry members cadr(entry))) rows))
    keys = wxOjDisplayFields()
    foreach(item wxOjItems(cell["textDisplays"])
      wxOjAllowed(item keys ref)
      owners = case(item["ownerType"]
        ("term" cell["terminals"]) ("net" cell["nets"]) ("inst" cell["instances"]))
      unless(owners && owners[item["owner"]] && wxOjPoint(item["origin"])
        error("JSON: missing textDisplay owner or location in %s\n" ref))
      data = foreach(mapcar field keys
        case(field
          ("layer" wxOjLayerPair(item[field]))
          (("origin" "height") wxOjMicron(item[field] scale))
          (t wxOjRaw(item[field]))))
      rows = cons(cons("display" data) rows))
    reverse(rows)))

procedure(wxOjPlan(doc library catalog targets)
  let((order profile rows)
    order = wxOjOrder(doc)
    profile = wxOjContract(doc library catalog)
    unless(doc["technologySha256"] == wxOjSha256(wxOjText(profile))
      error("JSON: technology signature mismatch. Verify the input and the PDK.\n"))
    rows = wxOjObj()
    foreach(ref order
      rows[ref] = wxOjCellPlan(doc ref profile targets))
    wxOjFields('("order" "targets" "rows") list(order targets rows))))

procedure(wxOjBuild(plan)
  let((ref)
    foreach(ref plan["order"] wxOjFreeTarget(plan["targets"][ref]))
    foreach(ref plan["order"]
      wxOjCreate(plan["targets"][ref] plan["rows"][ref]))))

procedure(wxOjRenamed(doc targets)
  let((library remap copyDoc cell copies)
    library = car(targets[doc["top"]])
    remap = wxOjObj() copies = wxOjObj()
    copyDoc = wxOjParse(instring(wxOjText(doc)))
    foreach(ref wxOjKeys(targets)
      remap[ref] = wxOjMasterId(targets[ref] library))
    foreach(ref wxOjKeys(copyDoc["cells"])
      cell = copyDoc["cells"][ref]
      foreach(inst wxOjKeys(cell["instances"])
        let((item)
          item = cell["instances"][inst]
          unless(wxOjAlias(item["master"]) item["master"] = remap[item["master"]])))
      wxOjMapPut(copies remap[ref] cell))
    copyDoc["cells"] = copies
    copyDoc["top"] = remap[doc["top"]]
    copyDoc["library"] = library
    wxOjNormalize(copyDoc)))

procedure(wxOjDifference(left right path)
  let((mismatch indexNum)
    cond(
      (tablep(left) && tablep(right)
        if(equal(wxOjKeys(left) wxOjKeys(right))
          then
            foreach(key wxOjKeys(left)
              unless(mismatch
                mismatch = wxOjDifference(left[key] right[key] strcat(path "." key))))
          else mismatch = strcat(path " (different keys)")))
      (listp(left) && listp(right)
        if(length(left) == length(right)
          then
            indexNum = 0
            foreach((item other) left right
              unless(mismatch
                mismatch = wxOjDifference(item other sprintf(nil "%s[%d]" path indexNum))
                indexNum = indexNum + 1))
          else mismatch = strcat(path " (different size)")))
      (!equal(left right) mismatch = path))
    mismatch))

procedure(wxOjVerify(doc targets catalog evidence)
  let((expected result actual mismatch dest)
    expected = wxOjRenamed(doc targets)
    result = wxOjCapture(targets[doc["top"]] catalog)
    actual = result["document"]
    mismatch = wxOjDifference(expected actual "layout")
    when(mismatch error("JSON: readback mismatch at %s\n" mismatch))
    when(evidence
      foreach(ref wxOjKeys(evidence)
        dest = wxOjMasterId(targets[ref] actual["library"])
        unless(equal(wxOjSortRecords(evidence[ref]) wxOjSortRecords(result["evidence"][dest]))
          error("JSON: geometry evidence mismatch in %s\n" ref))))
    result))

procedure(wxOjDestination(doc library cell view)
  let((targets original occupied key)
    original = wxOjMasterKey(doc["top"] doc["library"])
    targets = wxOjTargets(doc library "")
    targets[doc["top"]] = list(library wxOjSafeName(cell) wxOjSafeName(view))
    occupied = wxOjObj()
    foreach(ref wxOjKeys(targets)
      key = targets[ref]
      when(ref != doc["top"] && caddr(key) == caddr(original)
        key = list(library cadr(key) view)
        targets[ref] = key)
      wxOjMapPut(occupied wxOjMasterId(key library) t))
    targets))

procedure(wxOjLoadDoc(file)
  let((doc)
    doc = wxOjParse(infile(file))
    unless(tablep(doc) && doc["format"] == "oa-layout/1" && tablep(doc["cells"]) &&
        doc["cells"][doc["top"]]
      error("JSON: not a hierarchical layout file\n"))
    wxOjNormalize(doc)))

procedure(wxJsonCheck(file library techDir)
  let((doc catalog targets plan)
    doc = wxOjLoadDoc(file)
    catalog = wxOjTechRead(techDir doc["technology"])
    targets = wxOjTargets(doc library "")
    plan = wxOjPlan(doc library catalog targets)
    printf("JSON: checked %d cells. No OA write.\n" length(plan["order"]))
    plan["order"]))

procedure(wxJsonBind(file library techDir output)
  let((doc catalog profile targets)
    doc = wxOjLoadDoc(file)
    catalog = wxOjTechRead(techDir doc["technology"])
    profile = wxOjContract(doc library catalog)
    doc["technologySha256"] = wxOjSha256(wxOjText(profile))
    targets = wxOjTargets(doc library "")
    wxOjPlan(doc library catalog targets)
    wxOjSave(output doc)))

procedure(wxOjInstall(doc library cell view catalog update)
  let((top targets plan stage backup key before previous original previousTargets
       backupStamp stageStamp publishedStamp sourceMap candidate failure)
    wxOjCheckOpenFiles()
    top = doc["top"]
    targets = wxOjDestination(doc library cell view)
    key = targets[top]
    if(update
      then
        foreach(ref wxOjKeys(doc["cells"])
          when(ref != top && equal(key wxOjMasterKey(ref doc["library"]))
            error("JSON: cannot replace an input child with the top\n")))
        before = wxOjStamp(key)
        stage = wxOjTargets(doc library strcat(makeTempFileName("OjStage") "_"))
        backup = list(library makeTempFileName("OjBackup") caddr(key))
        plan = wxOjPlan(doc library catalog stage)
        previous = wxOjCapture(key catalog)
        original = previous["document"]
        previousTargets = wxOjObj()
        foreach(ref wxOjKeys(original["cells"])
          previousTargets[ref] = wxOjMasterKey(ref original["library"]))
        wxOjBuild(plan)
        stageStamp = wxOjStamp(stage[top])
        candidate = wxOjVerify(doc stage catalog nil)
        wxOjBackup(key backup before)
        printf("JSON: backup %L\n" backup)
        backupStamp = wxOjStamp(backup)
        previousTargets[original["top"]] = backup
        wxOjVerify(original previousTargets catalog previous["evidence"])
        sourceMap = wxOjObj()
        foreach(ref wxOjKeys(stage)
          sourceMap[wxOjMasterId(stage[ref] library)] = if(ref == top key stage[ref]))
        publishedStamp = wxOjPublish(stage[top] key before stageStamp)
        unless(errset(wxOjVerify(candidate["document"] sourceMap catalog candidate["evidence"]) nil)
          failure = errset.errset
          wxOjPublish(backup key publishedStamp backupStamp)
          previousTargets[original["top"]] = key
          wxOjVerify(original previousTargets catalog previous["evidence"])
          error("JSON: verification failed, previous top restored: %L\n" failure))
      else
        plan = wxOjPlan(doc library catalog targets)
        wxOjBuild(plan)
        wxOjVerify(doc targets catalog nil))
    printf("JSON: verified %L, %d cells\n" key length(plan["order"]))
    list(key backup)))

procedure(wxJsonImport(file library cell view techDir update)
  let((doc catalog)
    doc = wxOjLoadDoc(file)
    catalog = wxOjTechRead(techDir doc["technology"])
    unless(member(update list(t nil)) error("JSON: use nil for create, t for update\n"))
    wxOjInstall(doc library cell view catalog update)))

procedure(wxOjParent(path)
  let((tail)
    path = simplifyFilename(path)
    tail = rindex(path "/")
    cond(
      (!tail getWorkingDir())
      (strlen(path) == strlen(tail) "/")
      (t substring(path 1 strlen(path)-strlen(tail))))))

procedure(wxOjLayoutForWindow(win)
  let((cell)
    when(win && win != hiGetCIWindow() && win~>cellView~>cellViewType == "maskLayout"
      cell = geGetEditCellView(win)
      when(cell && cell~>cellViewType == "maskLayout" cell))))

procedure(wxOjActiveLayout()
  let((current options)
    current = wxOjLayoutForWindow(hiGetCurrentWindow())
    unless(current
      options = setof(win hiGetWindowList() wxOjLayoutForWindow(win))
      when(length(options) == 1 current = wxOjLayoutForWindow(car(options))))
    current))

procedure(wxOjPanelKey(form key)
  form->libField->value = car(key)
  form->cellField->value = cadr(key)
  form->viewField->value = caddr(key))

procedure(wxOjCurrentState(cv catalog)
  let((state)
    state = wxOjNewState()
    state["editing"] = cv
    wxOjExport(wxOjKey(cv) wxOjItems(catalog["deviceLibraries"]) state)
    wxOjCheckProfile(state["profile"] catalog)
    wxOjNormalize(state)
    state))

procedure(wxOjDeltaItems(before requested kind)
  let((counts key extra)
    counts = makeTable("wxOjExisting" 0)
    foreach(item wxOjItems(before[kind])
      key = wxOjText(item)
      counts[key] = counts[key]+1)
    foreach(item wxOjItems(requested[kind])
      key = wxOjText(item)
      if(counts[key] > 0 then counts[key] = counts[key]-1 else extra = cons(item extra)))
    reverse(extra)))

procedure(wxOjCurrentPlan(cv doc catalog)
  let((key existing ref before requested expected profile targets rows delta moves added obj prior
       changed message changes)
    wxOjCheckOpenFiles()
    key = wxOjKey(cv)
    unless(cv && cv == wxOjActiveLayout() && cv~>mode == "a" &&
        equal(key wxOjMasterKey(doc["top"] doc["library"]))
      error("JSON: Edit Current requires the same writable library, cell and view as the input.\n"))
    targets = wxOjTargets(doc car(key) "")
    wxOjOrder(doc)
    profile = wxOjContract(doc car(key) catalog)
    unless(doc["technologySha256"] == wxOjSha256(wxOjText(profile))
      error("JSON: process signature mismatch\n"))
    existing = wxOjCurrentState(cv catalog)
    ref = doc["top"]
    before = existing["cells"][ref]
    requested = doc["cells"][ref]
    foreach(child wxOjKeys(doc["cells"])
      unless(child == ref || (existing["cells"][child] &&
          !wxOjDifference(existing["cells"][child] doc["cells"][child] child))
        error("JSON: Edit Current cannot alter child %s\n" child)))
    foreach(field wxOjKeys(requested)
      unless(member(field '("instances" "shapes" "vias")) || !wxOjDifference(before[field] requested[field] field)
        error("JSON: cannot edit %s in place; use a separate view\n" field)))
    expected = wxOjParse(instring(wxOjText(before)))
    delta = wxOjObj()
    delta["nets"] = before["nets"]
    foreach(kind '("shapes" "vias")
      added = wxOjDeltaItems(before requested kind)
      foreach(item added
        when(item["terminal"] || item["pin"] || item["group"] || item["groupIndex"]
          error("JSON: pin and group edits require a separate view\n")))
      when(added
        delta[kind] = added
        expected[kind] = wxOjSortRecords(append(wxOjItems(before[kind]) added))))
    foreach(inst wxOjKeys(requested["instances"])
      obj = requested["instances"][inst]
      prior = when(before["instances"] before["instances"][inst])
      if(prior
        then
          changed = wxOjDifference(prior obj inst)
          when(changed
            when(prior["array"] || prior["group"] || !wxOjPoint(obj["origin"])
              error("JSON: unsupported change to %s\n" inst))
            foreach(field append(wxOjKeys(prior) wxOjKeys(obj))
              unless(member(field '("origin" "orientation")) ||
                  (equal(member(field prior->?) != nil member(field obj->?) != nil) &&
                   !wxOjDifference(prior[field] obj[field] field))
                error("JSON: only location and orientation may change for %s\n" inst)))
            moves = cons(list(inst wxOjMicron(obj["origin"] profile["dbuPerMicron"])
              wxOjOrient(obj["orientation"] || "R0")) moves))
        else
          unless(wxOjAlias(obj["master"]) && !obj["array"] && !obj["group"] &&
              !dbFindAnyInstByName(cv inst)
            error("JSON: only new named PDK instances are supported: %s\n" inst))
          wxOjDict(delta "instances")[inst] = obj)
      wxOjDict(expected "instances")[inst] = obj)
    changes = wxOjFields(list(ref) list(delta))
    rows = wxOjCellPlan(wxOjFields('("cells") list(changes)) ref profile targets)
    rows = setof(record rows car(record) != "net")
    message = sprintf(nil "Add: %d shapes, %d vias, %d instances. Move/rotate: %d. No deletion or save."
      length(delta["shapes"]) length(delta["vias"]) length(delta["instances"]) length(moves))
    wxOjFields('("cv" "key" "counter" "expected" "moves" "rows" "summary" "before")
      list(cv key dbGetCellViewCounter(cv) expected moves rows message before))))

procedure(wxOjApplyCurrent(plan catalog)
  let((cv nets pins inst old moves originalShapes originalVias originalInst row defn via net actual diff failure)
    cv = plan["cv"]
    unless(cv == wxOjActiveLayout() && cv~>mode == "a" && equal(wxOjKey(cv) plan["key"]) &&
        dbGetCellViewCounter(cv) == plan["counter"]
      error("JSON: active view changed; run Check again\n"))
    originalShapes = cv~>shapes
    originalVias = cv~>vias
    originalInst = cv~>instances
    nets = wxOjObj() pins = wxOjObj()
    foreach(item cv~>nets nets[item~>name] = item)
    unless(errset(progn(
      foreach(record plan["rows"]
        row = cdr(record)
        case(car(record)
          ("fig" wxOjDraw(cv nets row pins))
          ("via"
            defn = techFindViaDefByName(techGetTechFile(cv) car(row))
            via = dbCreateVia(cv defn cadr(row) caddr(row) nth(4 row))
            unless(via && !wxOjMasterProblem(via~>viaHeader~>master)
              error("JSON: via creation failed\n"))
            net = wxOjNetByName(nets cadddr(row))
            when(net dbAddFigToNet(via net)))
          ("inst" wxOjMakeInst(cv nets row))
          (t error("JSON: unsupported edit %L\n" car(record)))))
      foreach(change plan["moves"]
        inst = dbFindAnyInstByName(cv car(change))
        old = inst~>transform
        moves = cons(list(inst old) moves)
        inst~>transform = list(cadr(change) caddr(change) 1.0))
      actual = wxOjCurrentState(cv catalog)
      diff = wxOjDifference(plan["expected"] actual["cells"][actual["top"]] "current")
      when(diff error("JSON: edit mismatch at %s\n" diff))) nil)
      failure = errset.errset
      foreach(entry moves inst = car(entry) inst~>transform = cadr(entry))
      foreach(item cv~>instances unless(member(item originalInst) dbDeleteObject(item)))
      foreach(item cv~>vias unless(member(item originalVias) dbDeleteObject(item)))
      foreach(item cv~>shapes unless(member(item originalShapes) dbDeleteObject(item)))
      actual = wxOjCurrentState(cv catalog)
      when(wxOjDifference(plan["before"] actual["cells"][actual["top"]] "rollback")
        error("JSON: rollback incomplete; do not save. %L\n" failure))
      error("JSON: edit reverted: %L\n" failure))
    plan["summary"]))

procedure(wxOjWriteModeChanged()
  let((cv)
    when(boundp('wxOjUi) && wxOjUi && wxOjUi->writeMode->value == "Edit Current"
      cv = wxOjActiveLayout()
      if(cv
        then
          wxOjPanelKey(wxOjUi wxOjKey(cv))
          wxOjPanelMessage(wxOjUi "Edit Current: only additive geometry and named instance moves. Check first.")
        else
          wxOjUi->writeMode->value = "Create"
          wxOjPanelMessage(wxOjUi "Focus a writable layout first.")))))

procedure(wxOjCurrentPanel(form args doc catalog action)
  let((cv plan)
    cv = wxOjActiveLayout()
    unless(cv && equal(wxOjKey(cv) list(car(args) cadr(args) caddr(args)))
      error("JSON: target is not the active layout\n"))
    plan = wxOjCurrentPlan(cv doc catalog)
    cond(
      (action == "check" wxOjPanelMessage(form plan["summary"]))
      (action == "confirmed"
        unless(plan["counter"] == cadr(wxOjPendingUpdate) && cv == nth(4 wxOjPendingUpdate) &&
            caddr(wxOjPendingUpdate) == wxOjSha256(wxOjText(doc))
          error("JSON: target or input changed; check again\n"))
        wxOjPendingUpdate = nil
        wxOjApplyCurrent(plan catalog)
        wxOjPanelMessage(form strcat("Verified in memory. " plan["summary"])))
      (t
        wxOjPendingUpdate = list(args plan["counter"] wxOjSha256(wxOjText(doc)) action cv)
        hiDisplayAppDBox(?name 'wxOjEditBox ?dboxBanner "Edit Current"
          ?dboxText strcat(buildString(wxOjKey(cv) " / ") "\n" plan["summary"])
          ?dialogType hicWarningDialog ?dialogStyle 'modeless ?buttonLayout 'OKCancel
          ?defaultButton 2 ?callback "wxOjPanelAction(\"confirmed\")")))))

procedure(wxOjPanelMessage(form text)
  form->message->value = text
  printf("JSON: %s\n" text)
  text)

procedure(wxOjSuggestTech(form libName)
  let((lib tech path)
    when(libName && libName != ""
      lib = ddGetObj(libName)
      when(lib
        tech = techGetTechFile(lib)~>libName
        when(tech
          path = wxOjTechFile(wxOjUiTechDir tech)
          when(form->processFile->value == "" || form->processFile->value == form->wxDefaultTech
            form->processFile->value = path)
          form->wxDefaultTech = path
          form->processName->value = tech)))
    tech))

procedure(wxOjNewView(libName cellName viewName)
  let((choice count)
    choice = viewName
    count = 0
    while(libName && libName != "" && ddGetObj(libName cellName choice)
      count = count + 1
      choice = if(count == 1 strcat(viewName "_json") sprintf(nil "%s_json%d" viewName count)))
    choice))

procedure(wxOjSuggestedView(doc library cellName)
  let((key base choice indexNum targets taken)
    key = wxOjMasterKey(doc["top"] doc["library"])
    base = caddr(key)
    choice = base
    indexNum = 0
    when(library != "" && ddGetObj(library)
      taken = t
      while(taken
        targets = wxOjDestination(doc library cellName choice)
        taken = exists(ref targets->?
          let((target)
            target = targets[ref]
            caddr(target) == choice &&
              (ddGetObj(library cadr(target) choice) ||
               dbFindOpenCellView(ddGetObj(library) cadr(target) choice))))
        when(taken
          indexNum = indexNum + 1
          choice = if(indexNum == 1 strcat(base "_json") sprintf(nil "%s_json%d" base indexNum)))))
    choice))

procedure(wxOjSourcePreview(form)
  let((doc key path suggestCell suggestView newView techPath)
    path = form->layoutFile->value
    unless(isFile(path) error("Select an existing layout JSON file.\n"))
    doc = wxOjLoadDoc(path)
    key = wxOjMasterKey(doc["top"] doc["library"])
    suggestCell = form->cellField->value == "" || form->cellField->value == form->wxDefaultCell
    suggestView = form->viewField->value == "" || form->viewField->value == form->wxDefaultView
    form->sourceName->value = sprintf(nil "%s / %s / %s    (cells: %d)"
      car(key) cadr(key) caddr(key) length(doc["cells"]))
    when(form->libField->value == "" && ddGetObj(car(key))
      form->libField->value = car(key))
    when(suggestCell form->cellField->value = cadr(key))
    form->wxDefaultCell = cadr(key)
    newView = wxOjSuggestedView(doc form->libField->value form->cellField->value)
    when(suggestView form->viewField->value = newView)
    form->wxDefaultView = newView
    form->writeMode->value = "Create"
    form->processName->value = doc["technology"]
    techPath = wxOjTechFile(wxOjUiTechDir doc["technology"])
    when(form->processFile->value == "" || form->processFile->value == form->wxDefaultTech
      form->processFile->value = techPath)
    form->wxDefaultTech = techPath
    form->wxSourcePath = path
    wxOjPanelMessage(form
      if(form->libField->value != "" && techGetTechFile(ddGetObj(form->libField->value))~>libName != doc["technology"]
        "Process mismatch. Choose a destination library attached to the source technology."
        "Source loaded. Check the destination before importing."))))

procedure(wxOjFileChanged()
  let((form)
    form = wxOjUi
    when(form->direction->value == "Import" && form->layoutFile->value != form->wxSourcePath
      form->wxSourcePath = nil
      form->sourceName->value = ""
      wxOjPendingUpdate = nil
      form->writeMode->value = "Create"
      when(form->layoutFile->value != ""
        unless(errset(wxOjSourcePreview(form) nil)
          wxOjPanelMessage(form "Cannot load this file. Select a valid layout JSON file."))))))

procedure(wxOjFillCurrent(form)
  let((cv key dir file)
    cv = wxOjActiveLayout()
    unless(cv error("Focus a layout window or choose Library / Cell / View manually.\n"))
    key = wxOjKey(cv)
    form->writeMode->value = "Create"
    if(form->direction->value == "Export"
      then
        wxOjPanelKey(form key)
        dir = strcat(wxOjUiRoot "/output")
        file = wxOjNextLayoutFile(key dir)
        form->layoutFile->value = file
        form->sourceName->value = buildString(key " / ")
      else
        wxOjPanelKey(form list(car(key) cadr(key) wxOjNewView(car(key) cadr(key) caddr(key))))
        form->wxDefaultCell = form->cellField->value
        form->wxDefaultView = form->viewField->value
        form->sourceName->value = "Select the layout JSON to import.")
    wxOjSuggestTech(form car(key))
    if(form->direction->value == "Import" && form->layoutFile->value != ""
      then
        form->wxSourcePath = nil
        wxOjFileChanged()
      else
        wxOjPanelMessage(form
          if(dbIsCellViewModified(cv)
            "Current layout has unsaved edits. Save it before export."
            "Current edit cell detected. Check the fields below before running.")))))

procedure(wxOjStreamSection()
  hiCreateVerticalBoxLayout('streamSection ?frame "Layout JSON" ?spacing 7 ?items list(
    wxOjFileField('layoutFile "File")
    hiCreateStringField(?name 'sourceName ?prompt "Source" ?editable nil ?value ""))))

procedure(wxOjPanelMode(form)
  let((importing position desired)
    importing = form->direction->value == "Import"
    position = cadr(hiGetLayoutItemIndex(form 'streamSection))
    desired = if(importing 1 2)
    unless(position == desired
      hiDeleteItemFromLayout(position form 'main)
      unless(hiInsertItemToLayout(form wxOjStreamSection() ?index desired ?toLayout 'main)
        error("JSON: cannot move stream fields\n")))
    hiSetFieldEnabled(form->writeMode importing)
    form->writeMode->value = "Create"
    form->wxSourcePath = nil
    form->wxDefaultCell = ""
    form->wxDefaultView = "layout"
    form->layoutFile->value = ""
    form->sourceName->value = ""
    form->cellField->value = ""
    form->viewField->value = "layout"
    unless(errset(wxOjFillCurrent(form) nil)
      wxOjPanelMessage(form "Select a layout window or choose the library, cell and view manually."))))

procedure(wxOjReadPanel(form)
  let((libName cellName viewName file techFile)
    libName = wxOjSafeName(form->libField->value)
    cellName = wxOjSafeName(form->cellField->value)
    viewName = wxOjSafeName(form->viewField->value)
    wxOjMasterId(list(libName cellName viewName) libName)
    unless(ddGetObj(libName) error("Unknown library %s\n" libName))
    techFile = simplifyFilename(wxOjSafeName(form->processFile->value))
    file = simplifyFilename(wxOjSafeName(form->layoutFile->value))
    unless(pcreMatchp("[.]json$" file) && pcreMatchp("[.]json$" techFile) && file != techFile
      error("Select distinct .json files for layout and technology.\n"))
    list(libName cellName viewName file techFile
         form->direction->value form->writeMode->value)))

procedure(wxOjExecutePanel(form action)
  let((args library cell view file techFile key update doc catalog plan targets result tech libraries)
    when(action == "confirmed" &&
        (!wxOjPendingUpdate || !equal(wxOjReadPanel(form) car(wxOjPendingUpdate)))
      wxOjPendingUpdate = nil
      error("JSON: inputs changed; confirm the target again.\n"))
    case(action
      ("current" wxOjFillCurrent(form))
      ("catalog"
        library = wxOjSafeName(form->libField->value)
        techFile = simplifyFilename(wxOjSafeName(form->processFile->value))
        unless(pcreMatchp("[.]json$" techFile) error("Select a .json process file.\n"))
        tech = techGetTechFile(ddGetObj(library))~>libName
        unless(tech error("No technology attached to %s\n" library))
        libraries = parseString(form->deviceLibs->value " ,")
        result = wxJsonCatalog(library libraries techFile)
        form->processName->value = tech
        wxOjPanelMessage(form strcat("Created process file: " result)))
      (t
        when(form->direction->value == "Import" && form->layoutFile->value != form->wxSourcePath
          wxOjSourcePreview(form))
        args = wxOjReadPanel(form)
        library = car(args) cell = cadr(args) view = caddr(args)
        file = nth(3 args) techFile = nth(4 args)
        key = list(library cell view)
        tech = techGetTechFile(ddGetObj(library))~>libName
        if(nth(5 args) == "Export"
          then
            libraries = parseString(form->deviceLibs->value " ,")
            result = wxOjGenerate(key file techFile libraries action != "check")
            form->sourceName->value = buildString(key " / ")
            wxOjPanelMessage(form caddr(result))
          else
            catalog = wxOjTechRead(techFile tech)
            doc = wxOjLoadDoc(file)
            update = nth(6 args) == "Update"
            targets = wxOjDestination(doc library cell view)
            form->sourceName->value = sprintf(nil "%s    (cells: %d)"
              buildString(wxOjMasterKey(doc["top"] doc["library"]) " / ") length(doc["cells"]))
            cond(
              (nth(6 args) == "Edit Current" wxOjCurrentPanel(form args doc catalog action))
              (action == "check"
                plan = wxOjPlan(doc library catalog targets)
                if(update
                  then
                    wxOjStamp(key)
                    wxOjCapture(key catalog)
                  else foreach(ref plan["order"] wxOjFreeTarget(targets[ref])))
                wxOjPanelMessage(form sprintf(nil "Ready for %s: %d cells. No OA write."
                  nth(6 args) length(plan["order"]))))
              (t
                if(update && action != "confirmed"
                  then
                    wxOjPendingUpdate = list(args wxOjStamp(key) wxOjSha256(wxOjText(doc)) action)
                    hiDisplayAppDBox(?name 'wxOjConfirmBox ?dboxBanner "Update OA layout"
                      ?dboxText sprintf(nil "Replace %s / %s / %s?\nThe existing top will be backed up. Shared children are not overwritten." library cell view)
                      ?dialogType hicWarningDialog ?dialogStyle 'modeless
                      ?buttonLayout 'OKCancel ?defaultButton 2 ?callback "wxOjPanelAction(\"confirmed\")")
                  else
                    when(action == "confirmed"
                      unless(wxOjPendingUpdate && equal(args car(wxOjPendingUpdate)) &&
                          cadr(wxOjPendingUpdate) == wxOjStamp(key) &&
                          caddr(wxOjPendingUpdate) == wxOjSha256(wxOjText(doc))
                        error("Update inputs changed. Review and confirm again.\n"))
                      wxOjPendingUpdate = nil)
                    result = wxOjInstall(doc library cell view catalog update)
                    wxOjPanelMessage(form strcat("Verified: " buildString(car(result) " / ")
                      if(cadr(result) strcat("\nBackup: " buildString(cadr(result) " / ")) "")))))))))))

procedure(wxOjPanelAction(action)
  let((form result failure closeAfter)
    form = wxOjUi
    closeAfter = action == "run" ||
      (action == "confirmed" && wxOjPendingUpdate && cadddr(wxOjPendingUpdate) == "run")
    unless(action == "confirmed" wxOjPendingUpdate = nil)
    result = errset(wxOjExecutePanel(form action) nil)
    unless(result
      failure = errset.errset
      wxOjPanelMessage(form sprintf(nil "Stopped: %L" failure)))
    when(result && car(result) && closeAfter && !wxOjPendingUpdate && hiIsFormDisplayed(form)
      hiFormCancel(form))
    car(result)))

procedure(wxOjFileField(fieldName prompt)
  let((field)
    field = hiCreateFileSelectorField(?name fieldName ?prompt prompt ?mode 'anyFile
      ?value "" ?callback if(fieldName == 'layoutFile "wxOjFileChanged()" ""))
    field->hiFileDialogFilter = "JSON files (*.json);;All files (*)"
    field->hiSimplifyFilename = t
    field))

procedure(wxOjButton(fieldName label action)
  hiCreateButton(?name fieldName ?buttonText label
    ?callback sprintf(nil "wxOjPanelAction(%L)" action)))

procedure(wxOjCreatePanel()
  let((mode section files process actions status main form)
    mode = hiCreateHorizontalBoxLayout('directionRow ?spacing 10 ?items list(
      list(hiCreateRadioField(?name 'direction ?prompt "Operation"
        ?choices list("Export" "Import") ?value "Export" ?itemsPerRow 2
        ?callback list("wxOjPanelMode(wxOjUi)" "wxOjPanelMode(wxOjUi)")) 'stretch 1)
      wxOjButton('currentButton "Use Current Layout" "current")))
    section = hiCreateFormLayout('cellSection ?frame "Cell view" ?spacing 7 ?items list(
      ddHiCreateLibraryComboField(?name 'libField ?prompt "Library" ?editable t
        ?callback "wxOjSuggestTech(wxOjUi wxOjUi->libField->value)")
      ddHiCreateCellComboField(?name 'cellField ?prompt "Cell" ?editable t ?validationType 'allowAny)
      ddHiCreateViewComboField(?name 'viewField ?prompt "View" ?value "layout" ?editable t
        ?validationType 'allowAny)
      hiCreateRadioField(?name 'writeMode ?prompt "Write mode"
        ?choices list("Create" "Update" "Edit Current") ?value "Create" ?itemsPerRow 3
        ?callback list("" "" "wxOjWriteModeChanged()"))))
    files = wxOjStreamSection()
    process = hiCreateVerticalBoxLayout('techSection ?frame "Process" ?spacing 7 ?items list(
      hiCreateStringField(?name 'processName ?prompt "Technology" ?editable nil ?value "")
      wxOjFileField('processFile "Process JSON")
      hiCreateHorizontalBoxLayout('pdkRow ?spacing 7 ?items list(
        list(hiCreateStringField(?name 'deviceLibs ?prompt "Extra PDK libraries" ?value "") 'stretch 1)
        wxOjButton('catalogButton "Create Process File" "catalog")))))
    status = hiCreateMLTextField(?name 'message ?prompt "" ?value "Ready" ?editable nil ?enableWordWrap t)
    actions = hiCreateHorizontalBoxLayout('actionButtons ?spacing 8 ?items list(
      list('stretch_item 1) wxOjButton('checkButton "Check" "check")
      wxOjButton('runButton "Run" "run")
      wxOjButton('applyButton "Apply" "apply")
      hiCreateButton(?name 'closeButton ?buttonText "Close"
        ?callback "wxOjPendingUpdate=nil hiFormCancel(wxOjUi)")))
    main = hiCreateVerticalBoxLayout('main ?spacing 8 ?margins list(12 12 12 12)
      ?items list(mode section files process list(status 'stretch 1) actions))
    form = hiCreateLayoutForm('wxJsonPanel "JSON" main
      ?buttonLayout 'Empty ?dialogStyle 'modeless ?initialSize 760:590)
    hiInstantiateForm(form)
    ddHiLinkFields(form->libField form->cellField form->viewField)
    form))

procedure(wxJsonShow(mode)
  unless(member(mode '("Import" "Export")) error("Use Import or Export\n"))
  unless(boundp('wxOjUi) && wxOjUi wxOjUi = wxOjCreatePanel())
  wxOjPendingUpdate = nil
  wxOjUi->direction->value = mode
  wxOjPanelMode(wxOjUi)
  unless(hiIsFormDisplayed(wxOjUi) hiDisplayForm(wxOjUi))
  t)

procedure(wxJsonMenu()
  let((ciw menus)
    ciw = hiGetCIWindow()
    when(ciw
      menus = hiGetBannerMenus(ciw)
      unless(member('wxJsonCiwMenu menus)
        wxJsonCiwMenu = hiCreatePulldownMenu('wxJsonCiwMenu "JSON" list(
          hiCreateMenuItem(?name 'wxOjOut ?itemText "Export..." ?callback "wxJsonShow(\"Export\")")
          hiCreateMenuItem(?name 'wxOjIn ?itemText "Import..." ?callback "wxJsonShow(\"Import\")")))
        hiInsertBannerMenu(ciw wxJsonCiwMenu max(0 length(menus)-1))))))

when(!boundp('wxOjUiRoot) || isDir(strcat(wxOjParent(get_filename(piport)) "/processes"))
  wxOjUiRoot = wxOjParent(get_filename(piport)))
wxOjUiTechDir = strcat(wxOjUiRoot "/processes")
wxOjPendingUpdate = nil
when(isCallable('hiGetCIWindow) wxJsonMenu())
