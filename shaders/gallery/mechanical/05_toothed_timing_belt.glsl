#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-05-toothed-timing-belt
// Toothed timing belt | synchronous drive with exposed belt teeth
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform int uLightMode, uCamMode;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
uniform float uTime;
float travel;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., ALLOY=4., RUBBER=5., ENAMEL=6., GROUND=7., POLISHED=8.;
float pixel;
vec3 lamp;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float azimuth(vec2 p){return atan(p.y,p.x+1.e-8);}
float squared(float v){return v*v;}
float extrude(float shape,float ends){
    vec2 d=vec2(shape,ends);return min(max(d.x,d.y),0.)+length(max(d,0.));
}
float box2(vec2 p,vec2 b){vec2 v=abs(p)-b;return length(max(v,0.))+min(max(v.x,v.y),0.);}
float roundDisk(vec3 p,float radius,float halfWidth,float bevel){
    return extrude(length(p.xy)-(radius-bevel),abs(p.z)-(halfWidth-bevel))-bevel;
}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 foldSector(vec2 p,float count){
    float a=mod(azimuth(p)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
const float ROLL=0.530;
const vec3 CAMERA=vec3(.95,-2.9,2.10),TARGET=vec3(0,0,.38);
const vec3 BOUNDS_MIN=vec3(-2.09,-.86,0.),BOUNDS_MAX=vec3(2.09,.86,.98);
const vec2 FRAME=vec2(4.50,2.67);
const vec3 FLOOR_TINT=vec3(.105,.143,.17);
const float radius=.680,pitch=TAU*radius/20.,span=5.*pitch;
float tooth(float phase){return clamp(cos(phase)*1.48,-1.,1.);}
vec2 pulley(vec3 p,bool drive){
    p.xy=turn(travel/radius)*p.xy;
    float r=length(p.xy),angle=azimuth(p.xy);
    float toothR=radius-.058+.045*tooth(20.*angle);
    float rim=extrude(max((r-toothR)*.51,r-radius+.012)+.008,abs(p.z-.422)-.221)-.008;
    // A single rear guide flange leaves the tooth engagement visible from above.
    float flange=roundDisk(vec3(p.xy,p.z-.159),radius+.077,.046,.010);
    float webCut=extrude(r-.516-clamp(p.z-.636,0.,.014),.477-p.z);
    float wheel=max(min(rim,flange),-webCut);
    vec2 window=foldSector(turn(drive?.23:-.11)*p.xy,drive?5.:4.);
    wheel=max(wheel,.105+clamp(p.z-.465,0.,.013)-length(window-vec2(.371,0.)));
    float hub=roundDisk(vec3(p.xy,p.z-.405),drive?.249:.221,.387,.019);
    float bore=min(r-.117,box2(p.xy-vec2(.108,0),vec2(.043,.031)));
    bore-=clamp(p.z-.780,0.,.014);
    return vec2(max(min(wheel,hub),-bore),drive?ALLOY:STEEL);
}
vec2 scene(vec3 p){
    vec2 wheel=unite(pulley(p-vec3(-span,0,0),true),pulley(p-vec3(span,0,0),false));
    vec2 delta=p.xy-vec2(clamp(p.x,-span,span),0.);
    float r=length(delta),path=0.;
    if(p.x>span)path=radius*(PI*.5-azimuth(delta));
    else if(p.x< -span)path=PI*radius+2.*span+radius*mod(1.5*PI-azimuth(delta),TAU);
    else path=p.y<0.?PI*radius+span-p.x:2.*PI*radius+3.*span+p.x;
    // Ten pitches per straight run. The pitch is measured on the cord line.
    float inner=radius-.052+.045*tooth(TAU*(path-travel)/pitch);
    float belt2=max((inner-r)*.51,r-(radius+.074));
    float belt=extrude(belt2+.006,abs(p.z-.421)-.199)-.006;
    // A narrow line of winding is exposed along the cut edge of the belt.
    bool cord=p.z>.623 && abs(r-radius)<.004;
    return unite(wheel,vec2(belt,cord?GROUND:RUBBER));
}
float toolPhase(vec3 p,float m){
    vec2 q=p.xy-vec2(clamp(p.x,-span,span),0);
    return m==RUBBER?dot(p,vec3(117.,83.,146.)):length(vec2(abs(p.x)-span,p.y))*223.;
}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}

float seed(vec2 p){
    uvec2 a=uvec2(ivec2(p));
    uint h=a.x*2654435761u+a.y*2246822519u;
    h=(h^(h>>16))*3266489917u;
    return float(h^(h>>13))/4294967296.;
}
float grainAt(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(seed(i),seed(i+vec2(1,0)),f.x),
               mix(seed(i+vec2(0,1)),seed(i+1.),f.x),f.y)-.5;
}
vec3 studio(vec3 r,float rough){
    float b=.028+rough*rough*1.4;
    vec3 c=mix(vec3(.035,.047,.066),vec3(.23,.27,.33),smoothstep(-.1,.91,r.z));
    c*=1.-.81*card(r,vec3(-.3,.85,.55),vec2(.27,1.),b);
    c+=vec3(3.6,3.17,2.62)*card(r,lamp,vec2(.7,.39),b);
    c+=vec3(1.22,1.62,2.1)*card(r,vec3(.41,.86,.65),vec2(.17,1.24),b);
    c+=vec3(1.93,2.,2.05)*card(r,vec3(-.91,.57,.47),vec2(.105,.82),b);
    c+=vec3(2.1,1.98,1.73)*card(r,vec3(-.32,-1.,.24),vec2(.8,.095),b);
    return c;
}
// Print coordinates measured in the plane of the belt backing.
float stamp(vec2 q){
    vec2 v=vec2(abs(q.x)-.47,q.y);
    v.x+=.75*abs(v.y);
    float d=box2(vec2(abs(v.x)-.056,v.y),vec2(.023,.077));
    // 40 teeth, with an open four and an obround zero.
    vec2 a=q+vec2(.14,0.);
    d=min(d,box2(a-vec2(.031,0),vec2(.014,.076)));
    d=min(d,box2(a+vec2(0,.022),vec2(.069,.013)));
    d=min(d,box2(turn(.57)*(a-vec2(-.032,.026)),vec2(.014,.058)));
    d=min(d,abs(box2(q,vec2(.029,.042))-.022)-.014);
    d=min(d,box2(q-vec2(.148,0),vec2(.015,.076)));
    d=min(d,box2(q-vec2(.148,.062),vec2(.061,.014)));
    return 1.-smoothstep(-pixel,pixel,d);
}
vec3 normalAt(vec3 p){
    const vec2 e=vec2(.0011,0.);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,
        scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
float visibility(vec3 p){
    vec3 light=lamp;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,3.35*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return clamp(shadow,0.,1.);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.68,.35,.11);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,lamp),0.);
            vec3 bounce=albedo*(.16+.35*key+.45*studio(reflect(ray,n),.38));
            return mix(environment,bounce,.39*(1.-smoothstep(.18,1.35,t)));
        }
        t+=max(.004,h.x*.87);
        if(t>1.35)break;
    }
    return environment;
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=(uCamMode==1?vec3(-.66,-.34,.44):TARGET)+eye*6.5+right*uv.x+up*uv.y;
    vec3 ray=-eye;
    float floorT=-origin.z/ray.z;
    // Slab intersection bounds both the primary march and the empty background.
    vec3 a=(BOUNDS_MIN-origin)/ray,b=(BOUNDS_MAX-origin)/ray;
    vec3 enter=min(a,b),leave=max(a,b);
    float t=max(0.,max(enter.x,max(enter.y,enter.z)));
    float stop=min(floorT,min(leave.x,min(leave.y,leave.z)));
    vec2 hit=vec2(1.,0.);
    for(int k=0;k<140;k++){
        if(t>stop)break;
        hit=scene(origin+ray*t);
        if(hit.x<.00065)break;
        t+=max(hit.x*.85,.0003);
    }
    bool object=t<=stop && hit.x<.00065;
    vec3 p=origin+ray*(object?t:floorT);
    vec3 n=object?normalAt(p):vec3(0,0,1);
    float shadow=visibility(p+n*.004);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.055*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.22/float(j));
    }
    ao=clamp(ao,.32,1.);

    float key=max(0.,dot(n,lamp));
    vec2 local=vec2(p.x-(p.x<0.?-span:span),p.y);
    float r=length(local);
    vec2 delta=p.xy-vec2(clamp(p.x,-span,span),0.);
    float rad=length(delta);
    if(!object){
        vec2 uv=turn(.37)*p.xy;
        float grit=.24*grainAt(uv*4.)+.24*grainAt(uv*36.)+.29*grainAt(uv*214.);
        float rub=grainAt(uv*vec2(2.,112.));
        float pool=exp(-.119*dot(p.xy+vec2(.9,.3),p.xy+vec2(.9,.3)));
        float contact=smoothstep(-.13,.32,r-.75)*smoothstep(-.13,.26,abs(rad-.67));
        return exposure(FLOOR_TINT*(.18+.43*pool)*(1.+grit+.095*rub)
                        *(.22+.78*shadow)*ao*(.42+.58*contact));
    }
    if(hit.y==RUBBER || hit.y==GROUND){
        float s=p.x;
        if(abs(p.x)>span)s=sign(p.x)*(span+radius*atan(abs(delta.x),-delta.y));
        else if(p.y>0.)s=4.*span-p.x;
        s=mod(s+travel+4.*span,8.*span)-4.*span;
        vec2 q=vec2(s,p.z-.421);
        float edge=smoothstep(.3,.96,n.z);
        float outer=smoothstep(.69,.75,rad)*(1.-edge);
        vec2 uv=vec2(s,mix(p.z,rad,edge));
        float pores=grainAt(uv*233.);
        float bloom=grainAt(uv*vec2(7.,29.))+.5*grainAt(uv*58.);
        float tracks=grainAt(uv*vec2(3.,167.));
        vec2 bias=turn(.75)*uv;
        vec2 rib=sin(372.*bias+1.7*bloom);
        float cloth=rib.x*rib.y*(1.-smoothstep(1.5,3.,pixel*372.));
        float ink=stamp(q)*outer*smoothstep(-.46,.06,pores+.38*bloom);
        float cord=edge*(1.-smoothstep(.004,.006+pixel,abs(rad-radius+.001*pores)));
        float twist=sin(s*387.+rad*391.);
        vec3 base=mix(vec3(.029,.034,.039),vec3(.057,.061,.065),edge);
        base*=1.+.49*pores+.27*bloom+.24*tracks+.23*cloth;
        base=mix(base,vec3(.89,.45,.075),ink*.87);
        base=mix(base,vec3(.72,.49,.21)*(.82+.29*twist),cord);
        vec3 ns=normalize(n+.045*vec3(rib.x,pores,rib.y+tracks));
        float rim=pow(1.-clamp(dot(ns,eye),0.,1.),4.);
        vec3 sheen=studio(normalize(reflect(ray,ns)+.66*p),.53);
        vec3 c=base*(.39+key*shadow+.32*max(0.,dot(ns,normalize(vec3(.41,.86,.65)))))
              +(.023+.13*rim)*sheen*(.78+.48*tracks+.37*cloth+.5*pores);
        return exposure(c*ao*(.55+.45*shadow));
    }
    vec3 radial=vec3(local/max(r,.001),0);
    vec3 around=vec3(-radial.y,radial.x,0);
    float face=smoothstep(.76,.99,n.z);
    float chamfer=4.*abs(n.z)*(1.-abs(n.z));
    vec2 surfaceUV=turn(travel/radius)*local+p.z*vec2(.43,.71);
    float speck=grainAt(surfaceUV*213.);
    float haze=grainAt(surfaceUV*8.)+.6*grainAt(surfaceUV*47.);
    float cut=mix(p.z,r,face);
    float lay=grainAt(vec2(cut*145.,.7))+.58*grainAt(vec2(cut*316.,surfaceUV.y))*(1.-smoothstep(.55,1.72,pixel*316.));
    float rough=.245+.088*haze+.09*lay-.115*chamfer;
    vec3 ns=normalize(n+mix(vec3(0,0,1),radial,face)*(.108*lay+.022*speck)+around*.02*speck);
    vec3 ref=reflect(ray,ns);
    vec3 light=studio(normalize(ref+.60*vec3(p.xy,p.z-.5)),rough);
    vec3 h=normalize(eye+normalize(lamp-.32*p));
    float streak=exp(-squared(dot(h,around)/(.063+.33*rough))-squared(dot(h,radial)/.65));
    float glint=exp(-squared(dot(around,normalize(eye+normalize(vec3(.41,.86,.65)-.29*p)))/.14));
    light=mix(light,.36*light+vec3(1.56,1.35,1.1)*streak*key+vec3(.56,.73,.93)*glint,face);
    if(p.z<.642 || face<.99)light=nearbyReflection(p+n*.006,ref,light);
    vec3 metal=hit.y==ALLOY?vec3(.78,.77,.73):vec3(.46,.55,.65);
    float fres=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 c=mix(metal,vec3(.94),fres)*light*(.36+.64*shadow)+metal*(.028+.04*key*shadow);
    return exposure(c*ao*ao*(1.+.44*lay+.14*speck-.14*haze+.37*chamfer));
}
void main(){
    float cycle=fract(uTime/3.0);
    travel=1.06*sin(TAU*(cycle-.4));
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y);
    lamp=normalize(uLightMode==2?vec3(-1.,-.27,.28):uLightMode==3?vec3(.32,1.,.62):vec3(-.64,-.51,1.2));
    if(uCamMode==1)pixel*=.40;
    vec3 a=render(gl_FragCoord.xy+vec2(-.24,.19));
    vec3 b=render(gl_FragCoord.xy+vec2(.24,-.19));
    vec3 rgb=(a+b)*.5;
    if(uLightMode==1)rgb=vec3(dot(rgb,vec3(.2126,.7152,.0722)));
    fragColor=vec4(rgb,1.);
}
