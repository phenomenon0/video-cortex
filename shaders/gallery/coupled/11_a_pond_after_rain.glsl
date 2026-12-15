#version 300 es
// A Pond After Rain | Coupled Phenomena 11
// Hoskins hash and Narkowicz filmic fit. See notes.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.283185307;
float t,a,px,gust,release;
vec2 sun,origin;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
mat2 rot(float x){float c=cos(x),s=sin(x);return mat2(c,s,-s,c);}
float hash(vec2 p){
 vec3 q=fract(p.xyx*.1031);
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
vec3 field(vec2 p){
 vec2 i=floor(p),f=fract(p),u=f*f*(3.-2.*f);
 float A=hash(i),B=hash(i+vec2(1,0))-A,C=hash(i+vec2(0,1))-A,D=hash(i+1.)-A-B-C;
 return vec3(A+dot(vec2(B,C),u)+D*u.x*u.y,6.*f*(1.-f)*(vec2(B,C)+D*u.yx));
}
float n(vec2 p){return field(p).x;}
float fb(vec2 p){
 mat2 m=mat2(1.77,1.28,-1.28,1.77);
 return .54*n(p)+.27*n(m*p)+.13*n(m*m*p)+.06*n(m*m*m*p);
}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
vec2 orbit(float x){return vec2(cos(x),sin(x));}
float wind(float s){return gust*(bell((s-.49)*5.)*smoothstep(0.,.15,s)-.45*bell((s-.84)*6.)+.27*bell((s-1.08)*7.)+.1*sin(tau*s/3.));}
const vec2 base=vec2(-.435,.375);
vec2 blade(vec2 p,float s){
 float w=wind(s);
 return base+vec2(.034,-.029)*w+rot(-1.01+.22*w)*(p*vec2(1.-.08*w,1.+.08*w));
}
float margin(float h){
 return .317+.012*sin(6.*h-1.)+.005*sin(24.*h)+.008*n(vec2(h*68.,1.))-.095*exp(-abs(h+.052)*19.)-.033*bell((h-.62)*27.)-.018*bell((h+.65)*55.);
}
vec2 pin(float s,float side){return blade(orbit(side)*(margin(side)+.003),s);}
vec2 hit(float start,float side){return pin(start,side)+vec2(.032,-.195);}
vec2 wave(vec2 v,float age,float amp){
 if(age<=0.||release==0.)return vec2(0);
 float r=length(v),d=r-.78*age;
 float z=d/(.046+.115*age);
 float f=125.*d-120.*d*d;
 float env=bell(z)*smoothstep(0.,.045,age)*exp(-1.65*age)*smoothstep(0.,.022,r);
 return (1.-smoothstep(1.59,1.73,age))*amp*env*cos(f)*v/max(.001,r);
}
// Each track has a cruising orbit and an outward sprint timed by the wavefront.
vec3 fish(vec3 bg,vec2 p,vec2 home,float id){
 vec2 delta=home-origin;
 float idPhase=id*.094;
 float delay=.78+length((delta+orbit(2.6+idPhase)*.067)*vec2(1,1.43))/.78;
 vec2 course=orbit(delay*tau/3.+idPhase);
 delay=.78+length((delta+course*vec2(.078,.066))*vec2(1,1.43))/.78;
 float age=mod(t-delay,3.);
 vec2 away=normalize(delta);
 vec2 escape=(away*.143+vec2(-away.y,away.x)*home.y*.61)*release;
 float rise=sat(age/.4),decay=sat((age-.4)/1.19);
 float burst=rise*rise*(3.-2.*rise)-decay*decay*(3.-2.*decay);
 vec2 swim=orbit(a+idPhase);
 vec2 c=home+swim*vec2(.078,.066)+escape*burst;
 float size=.149+.057*fract(.74*id+.53);
 vec2 d=(p-c)/size;
 if(dot(d,d)>.48)return bg;
 // Tangent to the path, with eased yaw through the startle turn.
 vec2 v=vec2(-.078,.066)*swim.yx*(tau/3.);
 float speed=6.*(rise*(1.-rise)/.4-decay*(1.-decay)/1.19);
 vec2 velocity=v+escape*speed;
 // Let the head lead the body into the turn, even on near-opposing tracks.
 float bend=dot(v,escape);
 vec2 perp=vec2(-v.y,v.x);
 float steer=dot(perp,escape);
 velocity+=perp*clamp(steer*180.,-1.,1.)*max(0.,-bend*speed)*32.*(1.-smoothstep(.0,.019,abs(steer)));
 vec2 dir=velocity*inversesqrt(max(dot(velocity,velocity),1.e-10));
 vec2 f=vec2(dot(dir,d),dot(vec2(-dir.y,dir.x),d));
 float x=.36-f.x;
 if(x<-.025||x>1.027||abs(f.y)>.337)return bg;
 float kick=release*bell((age-.155)*6.5)*smoothstep(0.,.07,age);
 float beat=a*(3.+mod(id,3.))+id*2.7-5.9*x+kick*2.;
 float y=f.y-.024*sin(beat)*x-(.132+.137*kick)*sq(max(0.,x-.13))*sin(beat);
 float h=abs(y),aa=px/size+.003;
 float w=.084*sqrt(sat(1.-sq((min(x,.155)-.155)/.156)))*(1.-.8*smoothstep(.246,.83,x))*(1.-.064*bell((x-.195)*40.)+.083*bell((x-.33)*14.));
 float body=max(max(-x,x-.824),h-w);
 float tail=max(max(.76-x,x-1.+2.7*y*y),h-.017-.34*(x-.76));
 float sweep=.26+.14*sin(a*6.+id+2.);
 float wing=max(max(.225-x,x-.44+1.8*sq(h-.08)),abs(h-.07-(x-.225)*sweep)-.029*sin(14.6*(x-.225)));
 float dorsal=max(abs(x-.64)-.104,abs(y-.045*sin(beat)*smoothstep(.55,.74,x))-.017);
 float fin=min(dorsal,min(wing,tail));
 float depth=fract(id*.271+.24);
 float shade=bell((y+.052)/.096)*bell((x-.32)/.294)*smoothstep(-.023,.084,x);
 bg*=1.-shade*.28;
 if(min(body,fin)>aa)return bg;
 float ray=cos(57.*atan(h,max(.001,x-(x>.65?.706:.12))));
 vec3 gold=mix(vec3(.72,.17,.024),vec3(.84,.73,.49),smoothstep(.3,.75,fract(id*.38)));
 vec3 col=mix(bg,gold,.165+.053*ray+.1*bell(fin/.007));
 col=mix(bg,col,cover(fin,aa));
 float side=clamp(y/max(w,.001),-1.,1.);
 float top=sqrt(sat(1.-side*side));
 float l=dot(sun,vec2(-dir.y,dir.x));
 float roll=.18*sin(a*2.+id)+.42*kick;
 l=clamp(l+roll,-1.,1.);
 vec2 lattice=vec2(41.*x+abs(side)*.91,side*4.6);
 lattice.x+=.5*mod(floor(lattice.y),2.);
 float scales=n(lattice*1.62);
 float glint=smoothstep(.63,.95,hash(floor(lattice)))*bell((length(fract(lattice)-.5)-.37)*6.);
 
 vec3 skin=gold*(.35+.75*top+.53*l*side)*(.45+.61*scales);
 skin*=1.-.48*bell(y/.015)*smoothstep(.18,.32,x);
 skin*=1.-.53*bell((x-.24+.05*side*side)/.013);
 skin+=vec3(.73,.85,.77)*bell((side-.52*l)/.24)*(.074+.51*scales*scales+1.25*glint);
 skin*=1.-.59*bell((x-.123)*18.)*bell(side*1.36);
 skin+=vec3(.33,.41,.38)*bell((x-.214+.044*side*side)*102.)*top;
 skin*=1.-.67*bell((x-.023+.016*side*side)*143.);
 float eye=length(vec2(x-.103,h-.06));
 skin=mix(skin,vec3(.18,.43,.4),cover(eye-.027,aa));
 skin=mix(skin,vec3(.004,.008,.006),cover(eye-.019,aa));
 skin+=.82*bell(length(vec2(x-.099,h-.066))/.009);
 skin*=.66+.34*depth+.26*sin(27.*p.x+18.*p.y+sin(a+id));
 skin+=vec3(.17,.34,.33)*bell((side-.62*l)/.17)*smoothstep(.25,.6,x);
 skin=mix(skin,bg,.29*smoothstep(.49,.83,x));
 col=mix(col,skin,cover(body,aa));
 return mix(bg,col,.48+.38*depth);
}
vec3 pond(vec2 p){
 vec2 u=p*vec2(1.,1.43);
 vec2 b=orbit(a);
 vec2 slope=.012*field(u*5.+b*.41).yz+.005*field(u*16.-b.yx*.52).yz+.002*field(u*39.+b*.61).yz;
 vec2 still=slope;
 vec2 drift=.005*field(u*8.+.4*b).yz+.002*field(u*21.-b*.28).yz;
 slope+=wave((p+drift-origin)*vec2(1,1.43),t-.78,.168);
 slope+=wave((p+drift-hit(.99,.092))*vec2(1,1.43),t-1.26,.109);
 vec2 q=p+slope*.052;
 float stone=fb(q*9.+n(q*4.));
 float light=.68*n(q*4.+.4*stone)+.32*n(q*10.);
 vec3 bg=mix(vec3(.002,.009,.009),vec3(.012,.068,.059),smoothstep(.29,.83,light));
 bg+=vec3(.054,.041,.012)*smoothstep(.57,.77,stone)*light;
 if(q.x>-.296 && abs(q.y)<.56){
 const vec2 school[8]=vec2[8](vec2(-.066,-.09),vec2(.04,.083),vec2(.09,-.21),vec2(.19,-.037),
 vec2(.32,.094),vec2(.3,-.23),vec2(.435,-.064),vec2(.19,.205));
 for(int i=0;i<8;i++)bg=fish(bg,q,school[i],float(i));
 }
 vec2 r=u+slope*2.05;
 r.x+=.07*sin(4.*r.y+2.)+.025*sin(27.*r.y+r.x*7.);
 
 float canopy=fb(r*3.2+2.9)+.18*n(r*14.)+.09*n(r*34.)+.26*r.y-.074;
 float sky=smoothstep(.62,.96,canopy);
 float hot=bell(length((r-(uLightMode==2?vec2(-.52,.1):vec2(.41,.58)))*vec2(1.8,2.4)));
 vec3 tint=uLightMode==3?vec3(1.,.57,.26):vec3(.36,.635,.78);
 bg*=1.-sky*.36;
 bg+=tint*(.008+sky*sky*(.119+hot*.69));
 float caustic=.67*n(u*8.+.56*b+light)+.33*n(u*18.-b);
 // Sky aperture reflected in the tilted annular facets.
 vec2 wake=slope-still;
 float silver=smoothstep(.008,.091,dot(wake+still*.68,sun)+.13*length(wake));
 float gap=smoothstep(.52,.88,canopy+.17*caustic+.18*n(r*16.));
 bg+=tint*silver*silver*(.009+.195*gap)+vec3(1.,.86,.61)*bell((dot(slope,sun)-.075)*147.)*gap*.37;
 bg+=vec3(.84,.86,.65)*smoothstep(.77,.985,.62*n(r*47.)+.38*n(r*26.))*smoothstep(.673,.894,canopy)*.36;
 bg*=.77+.51*smoothstep(.55,.74,caustic);
 bg+=vec3(1.,.85,.54)*(hot+.12)*smoothstep(.87,1.01,canopy)*2.8;
 return bg;
}
vec3 bead(vec3 bg,vec2 p,float radius){
 if(dot(p,p)>sq(radius+px))return bg;
 vec2 q=p/max(.0001,radius);
 float r=length(q);
 vec3 c=bg*(.26+1.3*sat(-dot(q,sun)))+vec3(.006,.016,.014);
 c+=vec3(.49,.76,.89)*(.38*bell((r-.89)*14.)+2.9*bell(length(q-sun*.48)*5.)+.89*bell(length(q+sun*.66)*4.));
 return mix(bg,c,cover(length(p)-radius,px));
}
vec3 leaf(vec3 bg,vec2 p){
 if(p.x>.04||p.y<-.067)return bg;
 float w=wind(t);
 vec2 q=rot(1.01-.22*w)*(p-base-vec2(.034,-.029)*w)/vec2(1.-.08*w,1.+.08*w);
 float stalk=q.y+.23*q.x*q.x+.15*q.x;
 float stem=abs(stalk)-.004-.003*bell(q.x/.023);
 if(q.x<.01) bg=mix(bg,vec3(.28,.127,.018)*(1.+.67*sin(stalk*607.)),cover(stem,px));
 if(q.x<0.||length(q)>.38)return bg;
 float r=length(q),h=atan(q.y,q.x);
 float v=h+.048*sin(4.*h+1.)*r*3.+.009*sin(h*14.+r*15.)+.08*r;
 float rim=margin(h)+.002*(n(q*350.)-.5);
 float dist=max(r-rim,(abs(h)-.99-.14*sin(8.*r)-.18*r)*r);
 if(dist>px)return bg;
 float grooves=sin(38.*v+1.4*sin(15.*v))*.13+.21*sin(12.*v)+.08*sin(76.*v);
 float fork=91.*v+.24*sin(v*55.);
 float veins=bell(sin(fork)*3.1)+.64*bell(sin(fork+1.57*smoothstep(.088,.165,r+.026*sin(17.*v)))*3.3)*smoothstep(.09,.14,r);
 float wax=bell((grooves-.238)*14.)*bell((v-.55)*2.8);
 
 float mott=fb(q*27.);
 float pulp=n(q*670.);
 vec3 gold=mix(vec3(.109,.022,.003),vec3(1.36,.604,.028),sat(.25+1.13*r+.41*(mott-.5)+grooves));
 gold*=.81+.29*pulp+.29*veins;
 gold*=1.-.79*smoothstep(.628,.738,fb(q*113.)*.64+.36*mott+.102*bell(dist/.016));
 gold*=.72+.32*sin(6.*v+2.2)+.24*cos(v*18.+r*8.)+.11*veins;
 gold+=vec3(.233,.132,.017)*smoothstep(.4,.78,mott);
 gold*=1.-.58*bell((dist+.004)/.005)*n(q*176.);
 gold+=vec3(1.,.63,.119)*bell(dist/.003)*.75;
 gold+=vec3(.29,.26,.127)*wax*(.45+pulp);
 gold*=uLightMode==3?1.6:uLightMode==2?.54+.29*sin(v*14.):1.;
 vec2 grid=q*22.,i=floor(grid);
 vec2 loc=fract(grid)-.28-.42*vec2(hash(i),hash(i+31.));
 if(hash(i+17.)>.56) gold=bead(gold,loc/22.,.001+.009*sq(hash(i+21.)));
 return mix(bg,gold,cover(dist,px));
}
vec3 fall(vec3 col,vec2 p,float start,float side,float radius){
 float age=mod(t-start,3.);
 float s=release*(age<.275?age/.27:0.);
 vec2 c=pin(s>0.?start:t,side)+vec2(.032*s,-.195*s*s);
 float growth=1.-release*(1.-smoothstep(.32,2.58,age))*smoothstep(.251,.272,age);
 if(growth<.01)return col;
 float stretch=release*bell(((age>2.?age-3.:age)-.024)*18.);
 c.y-=radius*(.28+.34*stretch)*(1.-s)*growth;
 if(release>0. && age>2.63)c+=orbit(side-1.01+.22*wind(t))*.042*(smoothstep(2.63,3.,age)-1.)*smoothstep(2.63,2.82,age);
 return bead(col,(p-c)*vec2(1.+.19*stretch,.91-.27*stretch+.09*s),radius*growth);
}
void main(){
 t=3.*fract(uTime/3.);a=t*tau/3.;
 gust=uOpen==0.?1.:sat(uOpen);
 release=step(.5,gust);
 sun=normalize(uLightMode==2?vec2(-1.,.14):vec2(.63,.82));
 float zoom=uCamMode==1?2.5:1.;
 px=1./(zoom*uResolution.y);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=vec2(-.285,.129);
 origin=hit(.51,-.41);
 vec3 c=leaf(pond(p),p);
 c=fall(c,p,.51,-.41,.019);
 c=fall(c,p,.99,.092,.013);
 c*=1.-.54*dot(p,p);
 c=max(c,vec3(.0018));
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
