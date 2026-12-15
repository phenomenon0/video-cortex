#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-24-outline-stamp
// 24 · Emboss / deboss a closed signed outline on a selected face.
// outline < 0 inside ink. Positive islands within ink stay open (counters).
// face is normal height from the support surface. Supply an oriented chart
// covering the chosen face only. amount is signed: raised > 0, pressed < 0.
// draft is inward run per unit rise. shoulder blends cap into wall; it is
// limited by feature height. backing is available thickness before the back
// face, less any required residual wall. It limits a deboss, and also limits
// overlap of raised work with the base. All lengths are in model units.
// On curved faces the chart must remain one-to-one throughout the relief.
float outlineStamp(float stock, float outline, float face, float amount, float draft, float shoulder,
                   float backing) {
    if (amount == 0. || backing <= 0.) return stock;
    float height = amount > 0. ? amount : min(-amount, backing);
    float axial = amount > 0. ? face : -face;
    float taper = max(draft, 0.);
    float wall = (outline + taper * max(axial, 0.)) / sqrt(1. + taper * taper);
    float cap = axial - height;
    float r = clamp(shoulder, 0., height);
    float body = max(wall, cap);
    if (r > 0.) {
        float t = max(1. - abs(wall - cap) / r, 0.);
        body += .25 * r * t * t;
    }
    // For an emboss, root the die below the support. For a deboss the tool
    // opens through the front surface, so no cap there can leave a membrane.
    if (amount > 0.) return min(stock, max(body, -axial - min(backing, height)));
    return max(stock, -body);
}

uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
out vec4 fragColor;
// A closed B with two counters, formed from a stem and two lobes.
float stampLetter(vec2 q) {
    vec2 upper = vec2(max(q.x + .01, 0.) * .87, q.y - .255);
    vec2 lower = vec2(max(q.x - .016, 0.) * .81, q.y + .245);
    float body = max(smin(length(upper) - .285, length(lower) - .295,.083), -.365 - q.x);
    float holes = min(length(vec2(max(q.x + .018, 0.) * .88, q.y - .255)) - .136,
                      length(vec2(max(q.x - .004, 0.) * .84, q.y + .245)) - .144);
    holes = max(holes, -.156 - q.x);
    return max(body, -holes);
}

uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
float sq(float x){return x*x;}
float dome(float r){return .193-.101*r*r;}
float die(vec3 p){return stampLetter(vec2(p.x+.006,-p.z)*1.03)/1.03;}
float az(vec2 p){return atan(p.y,p.x+1e-8);}
bool section(){return uView==2||uOpen>.5;}
float medal(vec3 p){
    float r=length(p.xz), y=p.y, h=y-dome(r);
    float side=r-.98;
    if(r>.925){
        float cut=.013*(.5+.5*cos(100.*az(p.xz)));
        side+=cut*smoothstep(-.136,-.115,y)*(1.-smoothstep(.029,.045,y));
        side+=.003*(1.-smoothstep(.002,.012,abs(abs(y+.045)-.096)));
    }
    float d=smax(side,max(-.18-y,h),.034);
    if(r<.76) d=outlineStamp(d,die(p),h,.091,.21,.032,.17);
    d=outlineStamp(d,abs(r-.719)-.017,h,-.026,.27,.009,.18);
    d=outlineStamp(d,abs(r-.781)-.022,h,.032,.15,.016,.16);
    d=outlineStamp(d,abs(r-.927)-.037,h,.036,.22,.028,.16);
    if(r>.8 && r<.91){
        float a=mod(az(p.xz)+PI/84.,TAU/84.)-PI/84.;
        float bead=length(vec3(r*cos(a)-.847,r*sin(a),h+.005))-.023;
        d=smin(d,bead,.004);
    }
    return section()?max(d,-p.z):d;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00055,0);
    return normalize(vec3(medal(p+e.xyy)-medal(p-e.xyy),medal(p+e.yxy)-medal(p-e.yxy),medal(p+e.yyx)-medal(p-e.yyx)));
}
float shadow(vec3 p,vec3 l){
    float t=.003,s=1.;
    for(int i=0;i<42;i++){
        float d=medal(p+l*t);
        s=min(s,6.*d/t);
        if(d<.00015||t>2.2)break;
        t+=d*.78;
    }
    return clamp(s,0.,1.);
}
float pane(vec3 r,vec3 dir,vec2 size,float blur){
    vec3 w=normalize(dir),u=normalize(cross(w,vec3(0,1,0))),v=cross(w,u);
    vec2 q=abs(vec2(dot(r,u),dot(r,v)))-size*dot(w,r);
    return 1.-smoothstep(-blur,blur,max(q.x,q.y));
}
vec3 studio(vec3 r,float b){
    vec3 c=vec3(.046,.038,.034)+vec3(.24,.28,.36)*smoothstep(.15,1.,r.y);
    c+=vec3(2.8,2.55,2.35)*pane(r,vec3(-.64,.83,-.6),vec2(.29,.86),b);
    c+=vec3(1.1,1.32,1.65)*pane(r,vec3(.78,.41,-.65),vec2(.14,.82),b);
    c+=vec3(2.1,1.85,1.52)*pane(r,vec3(-.3,.12,.97),vec2(.48,.17),b);
    c+=vec3(.85,.96,1.2)*pane(r,vec3(.63,.04,.68),vec2(.11,.65),b);
    return c;
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float angle=uLightAzimuth+.58*sin(phase-1.65);
    mat2 turn=rot2(angle);
    vec3 l=normalize(vec3(-.64,uLightMode==2?.19:.83,-.60));
    if(uLightMode==3)l=normalize(vec3(.19,.36,-1));
    l.xz=turn*l.xz;
    vec3 eye=vec3(.56,3.32,2.61),aim=vec3(0,-.053,0);
    float lens=.263;
    if(uView==1)eye=vec3(1.2,1.25,4.);
    if(section())eye=vec3(1.25,1.42,-3.91);
    if(uView==3||uCamMode==1){aim=vec3(.22,.19,.22);lens=.115;}
    vec3 f=normalize(aim-eye),x=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize(f+lens*(x*uv.x+cross(x,f)*uv.y));
    float floorT=(eye.y+.18)/max(-rd.y,.00001);
    float t=max(0.,-dot(eye,rd)-1.02);
    bool hit=false;
    for(int i=0;i<165;i++){
        if(t>=floorT||t>5.5)break;
        float d=medal(eye+t*rd);
        if(d<.00009){hit=true;break;}
        t+=.74*d;
    }
    if(!hit){
        vec3 p=eye+rd*floorT;
        float gap=length(p.xz)-.96;
        if(section())gap=max(gap,-p.z);
        float vis=shadow(p+vec3(0,.001,0),l);
        float nap=.73+.31*vnoise(p.xz*325.)+.18*vnoise(p.xz*51.);
        return vec3(.006,.009,.015)*(1.-exp(-.14*dot(p.xz,p.xz)))+vec3(.019,.031,.045)*nap*(.33+.75*vis)*(.23+.77*smoothstep(0.,.29,gap))*exp(-.14*dot(p.xz,p.xz));
    }
    vec3 p=eye+t*rd,n=normalAt(p),v=-rd;
    float r=length(p.xz),a=az(p.xz),h=p.y-dome(r),letter=die(p);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float s=.009*float(i*i);
        ao-=.19*clamp(1.-medal(p+n*s)/s,0.,1.);
    }
    ao*=.45+.55*smoothstep(-.18,-.06,p.y);
    float key=max(0.,dot(n,l))*shadow(p+n*.001,l);
    bool gold=r>.75||(letter<.001&&h>.00022)||h<-.034;
    float grain=vnoise(p.xz*405.+p.y*175.);
    vec3 R=reflect(rd,n);
    R.xz=transpose(turn)*R.xz;
    float fres=pow(1.-clamp(dot(n,v),0.,1.),5.);
    if(gold){
        float spun=vnoise(vec2(r*550.,sin(a*8.)*3.));
        if(n.y<.45)spun=vnoise(vec2(p.y*510.,a*14.));
        vec3 brass=vec3(.84,.448,.137)*(.78+.27*spun+.19*grain);
        vec3 env=studio(R,.105)+vec3(.09,.073,.05)+.19*key;
        return mix(brass,vec3(1.),fres)*env*ao*ao;
    }
    // Engine-turned wave cuts beneath ruby vitreous enamel.
    float wave=TAU*39.*r+2.7*sin(16.*a+4.*r);
    float print=sin(wave)*smoothstep(.08,.26,r);
    vec3 under=normalize(n+vec3(cos(a),0,sin(a))*.32*print);
    float glow=pow(max(0.,dot(under,normalize(l+v))),12.);
    vec3 ruby=vec3(.36,.006,.012)*(.68+.18*grain+.079*print);
    ruby*=.38+.62*smoothstep(-.023,.001,h);
    vec3 glaze=studio(R,.077)*(.038+.9*fres);
    return ao*(ruby*(.13+.8*key+1.38*glow*(.2+key))+glaze*ao*(.49+.61*key));
}
// ACES approximation by Krzysztof Narkowicz.
void main(){
    vec3 c=vec3(0);
    for(int i=0;i<2;i++){
        vec2 uv=(2.*(gl_FragCoord.xy+vec2(.24,.19)*(2.*float(i)-1.))-uResolution)/uResolution.y;
        c+=.5*render(uv);
    }
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
